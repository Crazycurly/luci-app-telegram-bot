'use strict';
const db = require('telegram.storage');
const deliver = require('telegram.deliver');
const sample = require('telegram.samples');
db.init();
db.locked('test', function() {
	let path = db.run+'/test-result', job = db.read(path,{});
	if (job.result!='pending' || job.time<=time()-15) return;
	let cfg = db.settings(), live = job.sample=='report', outcome;
	try {
		let event = live ? require('telegram.report').current(cfg) : sample(job.sample,cfg);
		if (!event) die('Unknown sample');
		outcome = deliver(cfg, event, time(), function(sent,total) {
			db.locked('test-start', function() {
				let current = db.read(path,{});
				if (current.time==job.time && current.result=='pending')
					db.save(path,{ ...job, activity:time(), sent, total });
			});
		});
	} catch (e) {
		outcome = {status:'failure', detail:'internal'};
		db.logEvent(live?'daily':'test','failure','internal',live?'manual':job.sample);
	}
	db.locked('test-start', function() {
		let current = db.read(path,{});
		if (current.time==job.time && current.result=='pending')
			db.save(path, {time:time(), sample:job.sample, result:outcome.status, detail:outcome.detail || ''});
	});
});
