'use strict';

const engine = require('telegram.engine');
const msg = require('telegram.messages');
const dev = require('telegram.devices');
const db = require('telegram.storage');
const http = require('telegram.transport');
let count = 0;
function check(ok, name) {
	if (!ok) die('FAIL: ' + name + '\n');
	count++;
}

const id = '02:00:00:00:00:AA';
const cfg = { ...db.defaults, chat_id:'-10012345678', enabled:'1' };
const good = '123456789:placeholder_abcdef0123456789ABC';
check(db.validToken(good) && !db.validToken(good+'\nextra') && !db.validToken('bad'), 'token validation');
check(!db.validate(cfg,['en'],true), 'negative chat ID');
check(db.validate(cfg,['en'],false) == 'token', 'missing credential');
for (let key, bad in { chat_id:'1,2', notification_locale:'fr', lan:'x\ny', check_interval:'0',
		threshold:'-1', window_seconds:'foo', daily_time:'24:01', ipv4_source:'http://local' }) {
	let sample = { ...cfg };
	sample[key] = bad;
	check(db.validate(sample,['en'],true) == key, 'reject invalid ' + key);
}

let ips = {};
for (let family in [4,6]) {
	let a = family == 4 ? '192.0.2.7' : '2001:db8::1';
	let b = family == 4 ? '192.0.2.9' : '2001:db8::2';
	for (let source in ['interface:wan','ipify','ifconfig']) {
		check(!engine.ipChange(ips,family,source,a), 'initial address');
		check(!engine.ipChange(ips,family,source,null), 'lookup failure');
		let change = engine.ipChange(ips,family,source,b);
		check(change?.data.old == a && change?.data.value == b, 'retained baseline');
		check(!engine.ipChange(ips,family,source,b), 'duplicate address');
	}
}
check(engine.addresses([{address:'fe80::4'},{address:'2001:db8::2'},{address:'2001:db8::1'},
	{address:'2001:db8::FF',preferred:0}],6) == '2001:db8::1, 2001:db8::2','stable IPv6 set');
check(!engine.address('192.0.2.1\nx',4) && !engine.address('::1',4), 'invalid IP response');

check(engine.login('dispatcher.uc: luci: accepted login on /admin/services/telegram-bot for root from 192.0.2.1')?.success, 'LuCI CGI dispatcher');
let groups = {};
for (let service, lines in {
	SSH:["dropbear[12]: Bad password attempt for 'root' from 192.0.2.1:88",
	     "dropbear[19]: Pubkey auth succeeded for 'root' with ssh-ed25519 key from 192.0.2.1:89"],
	LuCI:['luci: failed login on /admin for root from 192.0.2.1',
	      'uhttpd[1]: luci: accepted login on /admin for root from 192.0.2.1']
}) {
	let bad = engine.login(lines[0]), success = engine.login(lines[1]);
	check(bad?.service == service && !bad.success && success?.success, 'parse '+service);
	for (let i=1; i<=6; i++)
		check(!!engine.authEvent(groups,bad,i,cfg) == (i==5), service+' threshold');
	check(!engine.authEvent(groups,{ ...bad, ip:'192.0.2.2' },7,cfg), 'source partition');
	check(engine.authEvent(groups,success,8,cfg)?.kind == 'login', 'successful login');
	check(!engine.authEvent(groups,bad,9,cfg), 'reset on success');
	check(!engine.authEvent(groups,bad,309,cfg), 'reset after inactivity');
}
check(!engine.login("dropbear[3]: Pubkey auth succeeded for 'bob', extra auth required from 192.0.2.1:4"),'partial');
check(!engine.login('dropbear[2]: Exit before auth from <192.0.2.1:22>: 5 failures'),'disconnect summary');
check(engine.login("dropbear[23]: Password auth succeeded for 'root' from [2001:db8::2]:1000")?.ip == '2001:db8::2','IPv6 peer');
let ctx = {}, both = {ip:'192.0.2.55',service:'SSH',success:false};
for (let i=1;i<=4;i++) engine.authEvent(ctx,both,i,cfg);
check(!engine.authEvent(ctx,{...both,service:'LuCI'},5,cfg) && engine.authEvent(ctx,both,5,cfg)?.kind=='failures','service partition');
check(!engine.authEvent(ctx,both,301,cfg) && !engine.authEvent(ctx,both,305,cfg), 'quiet period extends');

let known = {}, seen = {};
check(!engine.discover(known,null,true).changed && !known.initialized,'unavailable scan');
for (let n=0;n<20;n++) seen[sprintf('02:00:00:00:00:%02X',n)] = {name:'NAS'+n,ip:'192.0.2.'+(1+n)};
let batch = engine.discover(known,seen,true);
check(length(batch.events)==1 && batch.events[0].data.count==20,'one summary');
seen['02:00:00:00:00:01'].ip = '192.0.2.22';
check(!engine.discover(known,seen,true).changed,'address change');
seen[id] = {ip:'192.0.2.22'};
check(engine.discover(known,seen,true).events[0].kind == 'new','new MAC');
check(!engine.discover(known,seen,true).changed,'no replay');
check(!engine.mac('ff:ff:ff:ff:ff:ff') && !engine.mac(id+'\n') && engine.mac(lc(id))==id,'MAC normalization');

let current = {};
for (let row in [[true,null],[null,null],[false,'offline'],[false,null],[null,null],[true,'online'],[true,null]])
	check((engine.observe(current,id,row[0],{})?.kind ?? null) === row[1], 'first missed probe and recovery');
check(dev.interpret(0,'Unicast reply from 192.0.2.4 [02:00:00:00:00:AA]',id) === true,'matching response');
check(dev.interpret(1,'Sent 1 probes (1 broadcast(s))\nReceived 0 response(s)',id) === false,'timeout');
check(dev.interpret(1,'permission denied',id) === null && dev.interpret(2,'no device',id) === null,'broken probe');
let iface = {'ipv4-address':[{address:'192.0.2.1',mask:24}]};
check(dev.contains(iface,'192.0.2.44') && !dev.contains(iface,'192.0.2.1') && !dev.contains(iface,'192.0.3.1'),'LAN scope');

check(engine.dailyDue('2026-01-01','2026-01-02','08:00',cfg),'scheduled');
check(!engine.dailyDue('2026-01-02','2026-01-02','08:00',cfg) &&
      !engine.dailyDue('2026-01-01','2026-01-02','08:01',cfg),'once per day and no catchup');
for (let code, detail in {'400':'chat','401':'token','403':'forbidden','429':'limited','500':'response'})
	check(http.classify({status:'response',raw:sprintf('%J',{ok:false,error_code:int(code)})}).detail==detail, 'Telegram '+code);
check(http.classify({status:'response',raw:'invalid'}).status=='unknown','unconfirmed response');

let en=msg.catalog('en'), zh=msg.catalog('zh-TW');
check(index(msg.format(zh,{kind:'test'},'Lab',1),'測試通知')>=0,'Chinese test');
check(index(msg.format(msg.catalog('missing'),{kind:'test'},'Lab',1),'Test notification')>=0,'removed locale');
check(index(msg.format({en:en.en,dict:{test:'{bad}'}},{kind:'test'},'Lab',1),'Test notification')>=0,'invalid template fallback');
for (let n in [0,1,2,300]) {
	let hosts={};
	for (let i=0;i<n;i++) hosts['a'+i]={name:'測試機器 NAS 0123456789',ip:'192.0.2.1'};
	for (let c in [en,zh]) {
		let body = msg.format(c,{kind:'initial',data:{count:n,hosts}},'Lab',1);
		check(index(body,''+n)>=0 && length(body)<=4096 && !match(body,/\{[a-z]+\}/), 'summary '+n);
	}
}
let val = '<NAS> {mac} * test';
check(index(msg.format(zh,{kind:'online',data:{name:val,mac:id}},'Lab',1),val)>=0,'literal alias');
const report = require('telegram.report');
let id2='02:00:00:00:00:BB', id3='02:00:00:00:00:CC', id4='02:00:00:00:00:DD';
let inventoryCfg={...cfg,devices:{}}, past={}, live={available:true,hosts:{}};
inventoryCfg.devices[id]={track:true,alias:'家庭 NAS'};
inventoryCfg.devices[id2]={track:false,alias:''};
inventoryCfg.devices[id3]={alias:''};
check(dev.tracked(inventoryCfg.devices,id4) && dev.tracked(inventoryCfg.devices,id3),
	'default tracking for new and alias-only devices');
check(!dev.tracked(inventoryCfg.devices,id2),'explicit opt-out overrides default');
past[id]={name:'old',ip:'192.0.2.2'};
past[id2]={name:'Saved',ip:'192.0.2.3'};
live.hosts[id]={name:'current',ip:'192.0.2.100',online:false};
live.hosts[id4]={name:'Phone',ip:'192.0.2.4',online:true};
let summary=report.summary(inventoryCfg,live,{},past);
check(length(summary.data.devices)==4 && summary.data.visible==1 && summary.data.total==3 && summary.data.up==1 &&
	summary.data.down==1 && summary.data.unknown==1,'complete, unique inventory and tracked counts');
check(length(filter(summary.data.devices,row=>row.track))==3 &&
	!summary.data.devices[1].track,'shared device selection in LuCI and reports');
let rendered=msg.format(zh,summary,'Lab',1);
check(index(rendered,'家庭 NAS · 離線')>=0 && index(rendered,'192.0.2.100')>=0 &&
	index(rendered,'Saved · 狀態未知')>=0 && index(rendered,'Phone · 在線')>=0 &&
	index(rendered,'未命名裝置')>=0,'aliases, current IPs, untracked, saved and unnamed devices');
let unavailable=report.summary(inventoryCfg,{...live,available:false},{},past).data;
check(unavailable.visible==null && unavailable.unknown==3 &&
	length(filter(unavailable.devices,d=>d.status=='unknown'))==4,'unavailable LAN preserves all rows as unknown');
for (let n in [0,1,300]) {
	let hosts={};
	for (let i=0;i<n;i++) {
		let mac=sprintf('02:00:00:00:%02X:%02X',int(i/256),i%256);
		hosts[mac]={name:'家庭裝置 '+i,ip:'192.0.2.9'};
	}
	let snapshot=report.summary({...cfg,devices:{}},{available:true,hosts:{}},{},hosts);
	for (let c in [en,zh]) {
		let parts=msg.pages(c,snapshot,'Lab',1);
		check(n==300 ? length(parts)>1 : length(parts)==1,'daily page count '+n);
		for (let i,part in parts) {
			check(length(part)<=4096 && (length(parts)==1 || index(part,' · '+(i+1)+'/'+length(parts)+'\n')>=0),
				'numbered daily page within byte budget');
		}
		let body=join('\n',parts);
		for (let mac in keys(hosts))
			if (length(split(body,mac))!=2 || !length(filter(parts,p=>index(p,hosts[mac].name+' · ')>=0 && index(p,mac)>=0)))
				die('omitted, split or duplicate device '+mac);
		check(index(body,'{count}')<0,'complete daily inventory '+n);
	}
}
print('PASS ',count,' checks\n');
