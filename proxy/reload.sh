#!/bin/bash

docker exec caddy caddy reload --config /etc/caddy/Caddyfile --address unix//run/caddy/admin.sock
