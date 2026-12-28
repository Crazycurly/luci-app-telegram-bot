'use strict';

const fs = require('fs'), db = require('telegram.storage');
const msg = require('telegram.messages'), report = require('telegram.report'), deliver = require('telegram.deliver');
if (!fs.access('/.dockerenv') || getenv('TELEGRAM_OFFLINE_TEST')!='1' || fs.access('/sys/class/net/eth0'))
	die('Offline fixture required');
let cfg={...db.settings(),devices:{},name:'Lab'}, hosts={};
for (let i=0;i<85;i++)
	hosts[sprintf('02:00:00:00:09:%02X',i)]={name:'Device '+i,ip:'192.0.2.1'};
let event=report.summary(cfg,{available:true,hosts:{}},{},hosts);
let parts=msg.pages(msg.catalog(cfg.notification_locale),event,cfg.name,1);
if (length(parts)<2) die('small fixture');
function attempts() { return split(trim(fs.readfile('/tmp/attempts')),'\n'); }
let n=length(attempts()), progress=0;
let result=deliver(cfg,event,1,function(sent,total) {
	if (total!=length(parts) || sent!=++progress) die('incorrect progress');
});
let logs=attempts();
if (result.status!='sent' || length(logs)!=n+length(parts) || progress!=length(parts)-1)
	die('multipart delivery');
for (let i,body in parts)
	if (json(logs[n+i]).text!=body) die('wrong page or order');
fs.writefile('/tmp/mode','timeout');
let failure=deliver(cfg,event,1);
fs.writefile('/tmp/mode','ok');
if (failure.status!='unknown' || length(attempts())!=length(logs)+1)
	die('no resend or continuation after timeout');
print('PASS multipart report sent in order and stopped after unconfirmed delivery\n');
