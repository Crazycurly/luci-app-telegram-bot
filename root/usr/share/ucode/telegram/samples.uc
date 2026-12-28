'use strict';

// Only synthetic event data is passed through the real formatter and transport.
// Never ask the monitor to simulate a transition or read its device inventory.
function sample(id, cfg) {
	let host = { name:'Demo NAS', mac:'02:00:00:00:00:10', ip:'192.0.2.10' };
	let event = { kind:id, sample:id };
	switch (id) {
	case 'test': case 'boot':
		break;
	case 'ipv4_interface': case 'ipv4_public': case 'ipv6_interface': case 'ipv6_public':
		let v4 = substr(id,0,4)=='ipv4';
		event.kind = 'ip';
		event.data = {
			family:v4 ? 4 : 6, source:split(id,'_')[1],
			old:v4 ? '198.51.100.10' : '2001:db8::10',
			value:v4 ? '198.51.100.20' : '2001:db8::20'
		};
		break;
	case 'login_luci': case 'login_ssh': case 'failures_luci': case 'failures_ssh':
		let parts = split(id,'_');
		event.kind = parts[0];
		event.data = { service:parts[1]=='luci' ? 'LuCI' : 'SSH', ip:'203.0.113.25',
			count:cfg.threshold, seconds:cfg.window_seconds };
		break;
	case 'initial':
		event.data = {count:2, hosts:{
			'02:00:00:00:00:10':host,
			'02:00:00:00:00:11':{name:'Demo Phone',ip:'192.0.2.11'}
		}};
		break;
	case 'new': case 'online': case 'offline':
		event.data = host;
		break;
	case 'daily':
		event.data = {days:3, hours:2, minutes:15, visible:1, total:2, up:1, down:1, unknown:0,
			devices:[{...host, status:'online', track:true},
			         {name:'Demo Phone',ip:'192.0.2.11',mac:'02:00:00:00:00:11',status:'offline',track:true},
			         {name:'Demo TV',ip:'',mac:'02:00:00:00:00:12',status:'unknown',track:false}],
			ips:[{family:4,source:'interface',value:'198.51.100.20'},
			     {family:6,source:'public',value:'2001:db8::20'}]};
		break;
	default:
		return null;
	}
	return event;
}

return sample;
