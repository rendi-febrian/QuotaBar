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
const output = data => console.log(JSON.stringify(data));
const mode = process.env.MODE;
if (process.argv[2] === 'login') process.exit(0);
if (process.argv[2] === 'auth') {
  if (mode !== 'offline') output({loggedIn:mode !== 'signedOut'});
  process.exit(mode === 'signedOut' || mode === 'offline' ? 1 : 0);
}
readline.createInterface({ input: process.stdin }).on('line', line => {
  const {id,method,request_id,request} = JSON.parse(line);
  if (method === 'initialize') output({id,result:{}});
  if (method === 'account/read' && mode === 'signedOut') return output({id,result:{account:null}});
  if (method === 'account/read' && mode === 'offline') return output({id,error:{message:'Connection timed out'}});
  if (method === 'account/read') output({id,result:{account:{type:'chatgpt',email:'test@example.org',planType:'plus'}}});
  if (method === 'account/rateLimits/read' && mode)
    return output({id,error:{code:-32603,message:mode,data:{statusCode:Number(mode)||undefined}}});
  if (method === 'account/rateLimits/read')
    output({id,result:{rateLimits:{primary:{windowDurationMins:300,usedPercent:10},secondary:{windowDurationMins:10080,usedPercent:15},tertiary:{windowDurationMins:60,usedPercent:40,resetsAt:'2026-12-31T14:28:00Z'}},rateLimitResetCredits:{availableCount:2}}});
  if (request_id && mode && request.subtype === 'get_usage')
    return output({type:'control_response',response:{request_id,subtype:'error',error:mode}});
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
        if (['offline','signedOut','invalid_grant'].includes(process.env.MODE)) {
          if (process.env.MODE !== 'signedOut') console.debug('Cached credentials are not valid:',process.env.MODE);
          throw Error('Manual authorization is required but the current session is non-interactive.');
        }
        return {};
      };
      exports.setupUser = async () => {
        if (process.env.MODE === 'migrated') throw {
          ineligibleTiers:[{reasonCode:'UNSUPPORTED_CLIENT',reasonMessage:'Migrate to Antigravity'}]
        };
        return {projectId:'demo'};
      };
      exports.CodeAssistServer = class {
        async retrieveUserQuota() {
          if (process.env.MODE) throw {response:{status:Number(process.env.MODE)}};
          return {buckets:[{modelId:'demo',remainingFraction:0.42}]}}
      };
    `);
    function invoke(mode, scenario = '', extra = {}) {
      const output = execFileSync(process.execPath,[bridge,provider,mode,cwd],{
        cwd,timeout:8000,encoding:'utf8',
        env:{MODE:scenario,HOME:cwd,PATH:process.env.PATH,QUOTABAR_OPENAI:file,QUOTABAR_CLAUDE:file,...extra}
      });
      assert.ok(output.startsWith('\nQUOTABAR '));
      return JSON.parse(output.trim().slice('QUOTABAR '.length));
    }
    for (const mode of ['login','read']) {
      const data = invoke(mode);
      assert.equal(data.email,'test@example.org');
      const values = Object.values(data.quotas).map(q=>q.remainingPercentage);
      assert.deepEqual(values, {openai:[90,85,60],claude:[83,72],gemini:[42]}[provider]);
      if (provider === 'openai') assert.equal(data.resetCredits, 2);
    }
    if (provider === 'gemini') {
      const agy = join(cwd,'agy');
      const env = {QUOTABAR_AGY:agy, QUOTABAR_AGY_HOME:cwd};
      assert.equal(invoke('read','migrated').issue, 'agyMissing');
      writeFileSync(agy, `#!/usr/bin/env node
        const fs = require('node:fs');
        if (process.argv[2] === 'login' && process.argv[3] === '--status') {
          const user = fs.existsSync('switch') && fs.existsSync('requested') ? 'other' : 'Test';
          console.log('Signed in as ' + user + '@example.org (Google OAuth).');
        } else if (process.argv[2] === 'usage' && process.argv[3] === '--json') {
          fs.writeFileSync('requested','');
          const buckets = [{window:'weekly',remaining_fraction:0,reset_time:'2026-12-31T14:28:00Z'}];
          console.log(JSON.stringify({command:{data:{groups:[{name:'Gemini Models',buckets},{name:'Other',buckets:[{window:'weekly',remaining_fraction:1}]}]}}}));
        } else process.exit(1);
      `,{mode:0o700});
      for (const action of ['login','read']) {
        const result = invoke(action,'migrated',env);
        assert.deepEqual(result.quotas, {'7d':{remainingPercentage:0,resetAt:'2026-12-31T14:28:00Z'}});
      }
      writeFileSync(join(cwd,'switch'),'');
      rmSync(join(cwd,'requested'));
      for (let i=0;i<2;i++) {
        const result = invoke('read','migrated',env);
        assert.deepEqual(result,{email:'test@example.org',quotas:{},issue:'agyAccount'});
      }
    }
    const cases = {
      openai: {'401':'login', '429':'tooOften', '503':'network', 'unexpected status 401 Unauthorized':'login',
        'refresh_token_reused':'login', 'quota expired':'network'},
      claude: {'Session has expired':'login', 'HTTP 429':'tooOften', 'service unavailable':'network'},
      gemini: {invalid_grant:'login', '401':'login', '429':'tooOften','503':'network'}
    };
    for (const [scenario, error] of Object.entries({offline:'network', signedOut:'login', ...cases[provider]})) {
      assert.deepEqual(invoke('read', scenario), {error}, scenario);
    }
  });
}
