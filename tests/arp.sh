#!/bin/sh
for ip do :; done
n=$(echo "$ip" | cut -d. -f4)
if { [ "$n" = 2 ] || [ "$n" = 3 ]; } && [ -f /tmp/nas-offline ]; then
	printf 'Sent 1 probes (1 broadcast(s))\nReceived 0 response(s)\n'
	exit 1
fi
printf 'Unicast reply from %s [02:00:00:00:00:%02X] 1ms\n' "$ip" "$n"
