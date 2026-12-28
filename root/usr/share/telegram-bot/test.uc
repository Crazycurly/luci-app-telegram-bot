'use strict';
const db = require('telegram.storage');
const deliver = require('telegram.deliver');
db.init();
db.locked('test', function() {
	let outcome = deliver(db.settings(), {kind:'test'}, time());
	db.save(db.run+'/test-result', {time:time(), result:outcome.status, detail:outcome.detail || ''});
});
