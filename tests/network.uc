'use strict';
// This bus lives in the offline container. The loopback device substitutes
// for a LAN bridge, with no other network interface available.
const fs = require('fs'), loop = require('uloop');
loop.init();
const bus = require('ubus').connect();
const lan = bus.publish('network.interface.lan',{status:{call:function(req) {
	req.reply({up:!fs.access('/tmp/lan-down'),l3_device:'lo',
		'ipv4-address':[{address:'192.0.2.1',mask:24}]});
}}});
const wan = bus.publish('network.interface.wan',{status:{call:function(req) {
	req.reply({up:true,'ipv4-address':[{address:trim(fs.readfile('/tmp/wan'))}]});
}}});
const network = bus.publish('network.interface',{dump:{call:function(req) {
	req.reply({interface:[{up:true,route:[{mask:0}]}]});
}}});
loop.run();
