// Run in a private, per-account working directory. Never forward raw CLI output.
import { execFile, spawn } from 'node:child_process';
import { existsSync, mkdirSync, writeSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { createInterface } from 'node:readline';
import { randomUUID } from 'node:crypto';
import { promisify } from 'node:util';

const exec = promisify(execFile);
const [provider, action, tools] = process.argv.slice(2);
const login = action === 'login';
const home = process.cwd();
process.umask(0o077);
const children = new Set();
function finish(value) {
  for (const child of children) child.kill('SIGTERM');
  writeSync(1, '\nQUOTABAR ' + JSON.stringify(value) + '\n');
  process.exit(0);
}
process.on('SIGTERM', () => finish({error:'cancelled'}));
process.on('SIGINT', () => finish({error:'cancelled'}));
setTimeout(() => finish({error:'timeout'}), login ? 420000 : 45000).unref();
function start(file, args, options = {}) {
  const child = spawn(file, args, {stdio:['pipe','pipe','ignore'], ...options});
  children.add(child);
  child.once('close', () => children.delete(child));
  child.on('error', () => finish({error:'tool'}));
  return child;
}
function run(file, args, options) {
  return new Promise(resolve => {
    const child = start(file, args, options);
    child.stdin.end();
    child.stdout.resume();
    child.once('close', code => resolve(code === 0));
  });
}

async function dependency(pkg, version, file) {
  const dir = join(tools, provider + '-' + version + '-' + process.arch);
  const path = join(dir,'node_modules',pkg,file);
  if (!existsSync(path)) {
    if (!login && action !== 'prepare') finish({error:'missing'});
    mkdirSync(dir, {recursive:true, mode:0o700});
    const ok = await run('npm', ['install','--prefix',dir,'--ignore-scripts','--no-audit',
      '--no-fund','--no-save','--registry=https://registry.npmjs.org',pkg + '@' + version],
      {cwd:dir,env:{...process.env,HOME:tools}});
    if (!ok || !existsSync(path)) finish({error:'install'});
  }
  return path;
}

// Keep diagnostic text inside this process. Only explicit auth failures prompt a new login.
function failure(reason) {
  const status = Number(reason?.response?.status ?? reason?.data?.statusCode ?? reason?.status ?? reason?.code);
  const message = [reason?.response?.data?.error, reason?.code, reason?.message, reason?.error,
    typeof reason === 'string' ? reason : ''].filter(v => typeof v === 'string').join(' ');
  if (status === 429 || /\b(429|too many requests|rate_limit_exceeded)\b/i.test(message)) return 'tooOften';
  if (status === 401 || /\b(401 unauthorized|http 401|status(?: code)?[: ]+401|unauthenticated|invalid_grant|invalid_token|token_expired|refresh_token_(?:expired|revoked|reused)|not logged in|please (?:log|sign) in again|authentication required)\b/i.test(message) ||
      /\b(token|session|credentials?) (?:has |have |is |was )?(?:expired|revoked|invalid)\b/i.test(message)) return 'login';
  return 'network';
}

function rpc(file, args) {
  const child = start(file,args);
  const lines = createInterface({input:child.stdout})[Symbol.asyncIterator]();
  return async (message, id) => {
    child.stdin.write(JSON.stringify(message) + '\n');
    if (!id) return;
    while (true) {
      const line = await lines.next();
      if (line.done) throw Error('closed');
      let reply;
      try { reply = JSON.parse(line.value); } catch { continue; }
      if (reply?.id === id) {
        if (reply.error) throw reply.error;
        if ('result' in reply) return reply.result;
      }
      if (reply?.type === 'control_response' && reply.response?.request_id === id) {
        if (reply.response.subtype === 'error' || reply.response.error) throw reply.response.error;
        return reply.response.response;
      }
    }
  };
}

function percent(value, resetAt) {
  if (!Number.isFinite(value)) return undefined;
  return {remainingPercentage:Math.max(0,Math.min(100,value)),resetAt};
}

async function openAI() {
  process.env.CODEX_HOME = home;
  const file = process.env.QUOTABAR_OPENAI || await dependency('@openai/codex','0.180.0','bin/codex.js');
  if (action === 'prepare') return {ok:true};
  if (action === 'logout') return {ok:await run(file,['logout'])};
  if (login && !await run(file,['login'])) return {error:'login'};
  const call = rpc(file,['app-server']);
  await call({id:1,method:'initialize',params:{clientInfo:{name:'quotabar',title:'QuotaBar',version:'1.2.6'}}},1);
  await call({method:'initialized'});
  const {account} = await call({id:2,method:'account/read',params:{refreshToken:false}},2) ?? {};
  if (account === null) return {error:'login'};
  if (account?.type !== 'chatgpt') return {error:'tool'};
  const result = await call({id:3,method:'account/rateLimits/read'},3);
  const limits = result?.rateLimitsByLimitId?.codex ?? result?.rateLimits;
  const resetSummary = result?.rateLimitResetCredits ?? result?.rate_limit_reset_credits;
  const resetCount = resetSummary?.availableCount ?? resetSummary?.available_count;
  const quotas = {};
  for (const [key, window] of Object.entries(limits ?? {})) {
    const used = window?.usedPercent ?? window?.percentUsed;
    if (!Number.isFinite(used)) continue;
    const minutes = window.windowDurationMins;
    const label = minutes === 300 ? '5h' : minutes === 10080 ? '7d' : minutes ? minutes+' menit' : key;
    const reset = window.resetsAt ?? window.resetAt ?? window.reset_at;
    quotas[label] = percent(100-used, reset);
  }
  return {email:account.email,plan:account.planType,quotas,
    resetCredits:Number.isInteger(resetCount) && resetCount >= 0 ? resetCount : undefined};
}

async function claude() {
  process.env.CLAUDE_CONFIG_DIR = home;
  process.env.DISABLE_AUTOUPDATER = '1';
  process.env.DISABLE_TELEMETRY = '1';
  const file = process.env.QUOTABAR_CLAUDE ||
    await dependency('@anthropic-ai/claude-code-darwin-'+process.arch,'2.1.358','claude');
  if (action === 'prepare') return {ok:true};
  if (action === 'logout') return {ok:await run(file,['auth','logout'])};
  if (login && !await run(file,['auth','login','--claudeai'])) return {error:'login'};
  const status = start(file,['auth','status','--json']);
  status.stdin.end();
  let output = '';
  for await (const chunk of status.stdout) output += chunk;
  const info = JSON.parse(output);
  if (info.loggedIn === false) return {error:'login'};
  if (info.loggedIn !== true) return {error:'tool'};
  const call = rpc(file,['--print','--input-format','stream-json','--output-format','stream-json',
    '--verbose','--no-session-persistence','--tools','','--strict-mcp-config']);
  const request = (id, request) => call({type:'control_request',request_id:id,request},id);
  const init = await request('1',{subtype:'initialize'});
  const usage = await request('2',{subtype:'get_usage',skip_behaviors:true});
  const quotas = {};
  for (const [key,window] of Object.entries(usage?.rate_limits ?? {})) {
    if (Number.isFinite(window?.utilization))
      quotas[key] = percent(100-window.utilization,window.resets_at);
  }
  return {email:init?.account?.email ?? info.email,plan:usage?.subscription_type ?? init?.account?.subscriptionType,quotas};
}

// Antigravity uses the signed-in Mac account, separate from the isolated
// Gemini CLI profile. Never attribute its usage to a different Google account.
async function antigravity(email) {
  const file = process.env.QUOTABAR_AGY;
  const userHome = process.env.QUOTABAR_AGY_HOME;
  const unavailable = issue => ({email,quotas:{},issue});
  if (!file || !userHome) return unavailable('agyMissing');
  if (!email) return unavailable('agyAccount');
  const invoke = async args => {
    const command = exec(file, args, {
      timeout:12000, maxBuffer:512*1024,
      env:{HOME:userHome,PATH:process.env.PATH,LANG:'en_US.UTF-8',TMPDIR:process.env.TMPDIR}
    });
    children.add(command.child);
    try { return (await command).stdout; }
    finally { children.delete(command.child); }
  };
  const matches = async () => {
    const status = await invoke(['login','--status']).catch(() => '');
    const address = status.match(/^Signed in as ([^\s@]+@[^\s@]+) \(Google OAuth\)\.?$/m)?.[1];
    return address?.toLowerCase() === email.toLowerCase();
  };
  try {
    if (!await matches()) return unavailable('agyAccount');
    const response = JSON.parse(await invoke(['usage','--json']));
    if (!await matches()) return unavailable('agyAccount');
    const groups = response.command?.data?.groups;
    if (!Array.isArray(groups)) return unavailable('agyUsage');
    const gemini = groups.filter(group => /\bgemini\b/i.test(group?.name) && Array.isArray(group.buckets));
    const quotas = Object.create(null);
    for (const group of gemini) {
      for (const bucket of group.buckets) {
        const weekly = bucket.window === 'weekly';
        const session = ['5h','five_hour','five_hours'].includes(bucket.window);
        const label = weekly ? '7d' : session ? '5h' : bucket.name || bucket.window;
        if (!label) continue;
        const key = gemini.length === 1 ? label : group.name + ' · ' + label;
        const fraction = bucket.remaining_fraction;
        if (Number.isFinite(fraction) && fraction >= 0 && fraction <= 1) {
          quotas[key] = percent(100*fraction,bucket.reset_time);
        } else if (Number.isFinite(bucket.remaining_count) && bucket.remaining_count >= 0) {
          quotas[key] = {remaining:bucket.remaining_count,resetAt:bucket.reset_time};
        }
      }
    }
    return Object.keys(quotas).length ? {email,quotas} : unavailable('agyUsage');
  } catch (error) {
    if (error.code === 'ENOENT') return unavailable('agyMissing');
    return unavailable('agyUsage');
  }
}

async function google() {
  process.env.GEMINI_CLI_HOME = home;
  const path = await dependency('@google/gemini-cli-core','0.74.1','dist/index.js');
  if (action === 'prepare' || action === 'logout') return {ok:true};
  const g = await import(pathToFileURL(resolve(path)));
  const config = new g.Config({sessionId:randomUUID(),targetDir:home,cwd:home,model:'auto',
    interactive:false,acpMode:login,noBrowser:!login});
  // CLI Core 0.74.1 wraps both an offline check and missing credentials in
  // the same manual-auth error. Keep only the category of the original cause.
  let client, cachedFailure;
  const debug = console.debug;
  console.debug = (label, reason) => {
    if (label === 'Cached credentials are not valid:') cachedFailure = failure(reason);
  };
  try { client = await g.getOauthClient(g.AuthType.LOGIN_WITH_GOOGLE,config); }
  catch (error) {
    if (error?.message?.startsWith('Manual authorization is required')) return {error:cachedFailure ?? 'login'};
    throw error;
  } finally { console.debug = debug; }
  const email = new g.UserAccountManager().getCachedGoogleAccount();
  try {
    const user = await g.setupUser(client,config);
    const service = new g.CodeAssistServer(client,user.projectId);
    const {buckets} = await service.retrieveUserQuota({project:user.projectId});
    const quotas = {};
    for (const bucket of buckets ?? []) {
      if (!Number.isFinite(bucket.remainingFraction)) continue;
      const key = bucket.modelId || bucket.tokenType || 'Gemini';
      const window = percent(100*bucket.remainingFraction,bucket.resetTime);
      if (!quotas[key] || quotas[key].remainingPercentage > window.remainingPercentage) quotas[key] = window;
    }
    return {email,plan:user.userTierName ?? user.userTier,quotas};
  } catch (error) {
    if (error?.ineligibleTiers?.some(tier => tier.reasonCode === 'UNSUPPORTED_CLIENT' &&
        /antigravity/i.test(tier.reasonMessage))) return antigravity(email);
    // A valid account can lack Code Assist access. Preserve it on sign-in.
    if (failure(error) === 'login') throw error;
    if (login || error?.response?.status === 403) return {email,quotas:{}};
    throw error;
  }
}

try {
  const handler = {openai:openAI,claude,gemini:google}[provider];
  finish(await handler());
} catch (error) { finish({error:failure(error)}); }
