'use strict';

const fs=require('fs'), db=require('telegram.storage'), bus=require('ubus').connect();
if (!fs.access('/.dockerenv') || getenv('TELEGRAM_OFFLINE_TEST')!='1' || fs.access('/sys/class/net/eth0'))
	die('Offline fixture required');
const mac='02:00:00:00:00:99';
function save(fields, expected) {
	let reply = bus.call('luci.telegram_bot','set_tracking',{mac,...fields});
	if (!reply?.ok) die('save tracking failed');
	let device = db.settings().devices[mac];
	let rows = bus.call('luci.telegram_bot','devices',{}).devices;
	let row = filter(rows,r=>r.mac==mac)[0];
	if (!device || !row || device.track!==expected || row.track!==expected || device.alias!=fields.alias)
		die('unexpected saved tracking selection');
}
save({alias:'Tablet'},true);
save({alias:'Tablet',track:false},false);
save({alias:'Desk'},false);
save({alias:'',track:true},true);
save({alias:'',track:false},false);
print('PASS default tracking, alias edits, re-enabling and persistent opt-out without alias\n');
