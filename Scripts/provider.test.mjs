import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const bridge = fileURLToPath(new URL('../Resources/provider.mjs', import.meta.url));
const cli = `#!/usr/bin/env node
const readline = require('node:readline');
if (process.argv[2] === 'auth' || process.argv[2] === 'login') process.exit(0);
const output = data => console.log(JSON.stringify(data));
readline.createInterface({ input: process.stdin }).on('line', line => {
  const {id,method,request_id,request} = JSON.parse(line);
  if (method === 'initialize') output({id,result:{}});
  if (method === 'account/read') output({id,result:{account:{type:'chatgpt',email:'test@example.org',planType:'plus'}}});
  if (method === 'account/rateLimits/read')
    output({id,result:{rateLimits:{primary:{windowDurationMins:300,usedPercent:10},secondary:{windowDurationMins:10080,usedPercent:15}}}});
  if (request_id) {
    const response = request.subtype === 'initialize' ? {account:{email:'test@example.org'}} :
      request.subtype === 'get_usage' && request.skip_behaviors ?
      {subscription_type:'pro',rate_limits:{five_hour:{utilization:17},seven_day:{utilization:28}}} : {};
    output({type:'control_response',response:{request_id,response}});
  }
});
`;

for (const provider of ['openai','claude','gemini']) {
  test(provider + ' login and background refresh with isolated fixtures', t => {
    const cwd = mkdtempSync(join(tmpdir(), 'quotabar-'));
    t.after(() => rmSync(cwd, {recursive:true,force:true}));
    const file = join(cwd,'fixture.cjs');
    writeFileSync(file,cli,{mode:0o700});
    const google = join(cwd,'gemini-0.74.1-'+process.arch,'node_modules/@google/gemini-cli-core/dist/index.js');
    mkdirSync(dirname(google), {recursive:true});
    writeFileSync(google,`
      exports.Config = class {constructor(params) {Object.assign(this,params)}};
      exports.UserAccountManager = class {getCachedGoogleAccount(){return 'test@example.org'}};
      exports.AuthType = {LOGIN_WITH_GOOGLE:1};
      exports.getOauthClient = async (type, config) => {
        if (config.noBrowser !== (process.argv[3] === 'read')) throw Error('browser');
        return {};
      };
      exports.setupUser = async () => ({projectId:'demo'});
      exports.CodeAssistServer = class {
        async retrieveUserQuota() {return {buckets:[{modelId:'demo',remainingFraction:0.42}]}}
      };
    `);
    for (const mode of ['login','read']) {
      const output = execFileSync(process.execPath,[bridge,provider,mode,cwd],{
        cwd,timeout:8000,encoding:'utf8',
        env:{HOME:cwd,PATH:process.env.PATH,QUOTABAR_OPENAI:file,QUOTABAR_CLAUDE:file}
      });
      const data = JSON.parse(output.trim().slice('QUOTABAR '.length));
      assert.equal(data.email,'test@example.org');
      const values = Object.values(data.quotas).map(q=>q.remainingPercentage);
      assert.deepEqual(values, {openai:[90,85],claude:[83,72],gemini:[42]}[provider]);
    }
  });
}
