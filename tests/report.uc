'use strict';
const fs = require('fs'), db = require('telegram.storage'), bus = require('ubus').connect();
const report = require('telegram.report'), sys = require('luci.core');
if (!fs.access('/.dockerenv') || getenv('TELEGRAM_OFFLINE_TEST')!='1' || fs.access('/sys/class/net/eth0'))
	die('Offline fixture required');
const mode = ARGV[0], active = mode=='active', cfg = db.settings();
function call(method) { return bus.call('luci.telegram_bot',method,{}); }
function attempts() { return split(trim(fs.readfile('/tmp/attempts')),'\n'); }
let stamp = db.root+'/last-day', before = fs.readfile(stamp), count = length(attempts());
if ((mode=='scheduled') != !!before) die('unexpected daily marker');
if (active && (cfg.daily!='0' || cfg.enabled!='1')) die('schedule must be off');
let current = report.current(cfg);
let uptime = sys.sysinfo().uptime;
if (!current.manual || current.sample || current.kind!='daily' ||
    current.data.days!=int(uptime/86400) || current.data.hours!=int(uptime/3600)%24)
	die('actual uptime');
let ack = call('send_report');
if (!ack?.ok || ack.test.sample!='report') die('manual send failed');
let result;
for (let tries=0;tries<100;tries++) {
	sleep(50);
	result=call('status').test;
	if (result.result!='pending') break;
}
if (result.result!='sent' || result.sample!='report') die('report result');
let rows=attempts(), payload=json(rows[count]);
if (length(rows)!=count+1 || payload.chat_id!=cfg.chat_id ||
    match(payload.text,/\[TEST\]|【測試】|Demo NAS|Demo Phone/)) die('expected one real report');
let online=active?20:21;
let expected = mode=='passive' ? ['每日狀態摘要','介面 IPv4：192.0.2.8','在線：0 台','★ tablet · 狀態未知','裝置清單：共 1 台'] :
	['Daily report','Interface IPv4: 192.0.2.9','Public IPv6: '+(active?'2001:db8::8':'2001:db8::9'),
	 'Online: '+online+' · Tracked: '+online,'★ NAS · Online','★ host3 · Online','⚪ tablet · Unknown',
	 'Tracked online: '+online+' · Offline: 0 · Unknown: 0'];
for (let word in expected)
	if (index(payload.text,word)<0) die('missing '+word+' in '+payload.text);
if (mode!='passive') {
	let devices=call('devices').devices;
	if (length(devices)!=length(current.data.devices)) die('inventory mismatch');
	for (let row in devices)
		if (length(split(payload.text,row.mac))!=2) die('missing or repeated device '+row.mac);
}
if (mode=='scheduled') {
	let actual=filter(map(rows,r=>json(r).text),t=>index(t,'Daily report')>=0);
	if (length(actual)!=3 || index(actual[1],'tablet · Unknown')<0 || index(actual[1],'02:00:00:00:00:02')<0)
		die('scheduled report omitted devices');
}
if (fs.readfile(stamp)!==before) die('changed scheduled report marker');
let entry=call('logs').entries[0];
if (entry.kind!='daily' || entry.label!='manual' || entry.result!='sent') die('manual log');
print('PASS actual daily report, ',mode,' mode, saved destination, no schedule change\n');
