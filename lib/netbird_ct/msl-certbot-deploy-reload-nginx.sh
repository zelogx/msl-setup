#!/bin/sh
# Zelogx(TM) Multi-Project Secure Lab Setup
# certbot deploy hook (installed by 0212 in /etc/letsencrypt/renewal-hooks/deploy/):
# reload Nginx after a renewed certificate is deployed.
systemctl reload nginx
