'use strict';
const fs = require('fs'), db = require('telegram.storage'), bus = require('ubus').connect();
const msg = require('telegram.messages'), sample = require('telegram.samples');
if (!fs.access('/.dockerenv') || getenv('TELEGRAM_OFFLINE_TEST')!='1' || fs.access('/sys/class/net/eth0'))
	die('Offline fixture required');
const cases = {
	boot:['Router started','路由器已開機'],
	ipv4_interface:['Interface IPv4','介面 IPv4'], ipv4_public:['Public IPv4','公網 IPv4'],
	ipv6_interface:['Interface IPv6','介面 IPv6'], ipv6_public:['Public IPv6','公網 IPv6'],
	login_luci:['Successful LuCI','成功登入 LuCI'], login_ssh:['Successful SSH','成功登入 SSH'],
	failures_luci:['Repeated LuCI','LuCI 連續登入失敗'], failures_ssh:['Repeated SSH','SSH 連續登入失敗'],
	initial:['Initial device list','已建立裝置清單'], new:['New device','發現新裝置'],
	offline:['is offline','已離線'], online:['back online','已恢復上線'], daily:['Daily report','每日狀態摘要']
};
function call(method, args) { return bus.call('luci.telegram_bot',method,args || {}); }
let cfg = db.settings();
if (cfg.enabled!='0') die('tests must work with monitoring off');
for (let id in ['report','unlisted','login',';echo', '../settings', '__proto__'])
	if (call('test',{sample:id})?.error!='sample') die('invalid sample '+id);
let paths = ['/etc/config/telegram_bot', db.root+'/token', db.root+'/known.json',db.root+'/last-day',db.run+'/state'];
let before = map(paths,p=>fs.readfile(p));
let n = 1;
for (let id,words in cases) {
	let event = sample(id,cfg);
	for (let i,lang in ['en','zh-TW']) {
		let body=msg.format(msg.catalog(lang),event,'Lab',1);
		if (index(body,i==0?'[TEST]':'【測試】')!=0 || index(body,words[i])<0 || match(body,/\{[a-z]+\}/))
			die('sample translation '+id+' '+lang);
	}
	let ack=call('test',{sample:id});
	if (!ack?.ok || ack.test.sample!=id) die('start '+id+' '+sprintf('%J',ack));
	let status;
	for (let tries=0;tries<100;tries++) {
		sleep(50);
		status=call('status').test;
		if (status.result!='pending') break;
	}
	if (status.result!='sent' || status.sample!=id) die('test result '+id);
	let attempts=split(trim(fs.readfile('/tmp/attempts')),'\n');
	if (length(attempts)!=++n) die('duplicate or missing message '+id);
	let payload=json(attempts[n-1]);
	if (payload.chat_id!=cfg.chat_id || index(payload.text,'【測試】')!=0 || index(payload.text,words[1])<0)
		die('wrong payload '+id);
	if (id=='daily' && index(payload.text,'198.51.100.20')<0) die('daily test used live data');
	let entry=call('logs').entries[0];
	if (entry.kind!='test' || entry.label!=id || entry.result!='sent') die('log '+id);
}
for (let i,path in paths)
	if (fs.readfile(path)!==before[i]) die('sample changed '+path);
print('PASS ',length(keys(cases)),' alert examples in both languages, one message per click and unchanged monitor state\n');
