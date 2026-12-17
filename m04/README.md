# M4 · Virtual hosts, reverse proxy and TLS

You serve two sites from one Tomcat, put nginx in front of it, switch to HTTPS, and make sure the portal still knows who its visitors are.

> **Ticket LB-104** · from: information security
>
> "Plain HTTP, on a bare port, on the internet? Put it behind a proxy, on HTTPS, and log the real client address."
>
> **Done when:** the portal answers on HTTPS behind nginx, plain HTTP redirects to it, port 8080 is closed to the outside, and Tomcat sees the visitor's own address (Exercise 3).

**Time:** about 80 minutes (Exercise 1: 15 min, Exercise 2: 20 min, Exercise 3: 20 min, Exercise 4: 10 min, break-fix: 15 min).

**You need:** Tomcat on port 8080 and `portal.war`, built in Module 3. `lab start m04` provides both.

## Before you start

```bash
lab update
lab start m04
cd ~/lab/work/m04
MYIP=$(hostname -I | cut -d' ' -f1); echo $MYIP
```

`MYIP` is this server's own network address. You use it to call the server the way a visitor from outside would. Set it again if you open a new terminal.

The names `app1.lab.local` and `app2.lab.local` are in `/etc/hosts` and point to this server, so you need no DNS.

## Exercise 1: Two sites, one Tomcat

**1.1 Prepare two sites.** The portal becomes the front page of `app1`, a small page the front page of `app2`:

```bash
install -d -m 2775 /opt/apps/app1 /opt/apps/app2/ROOT
cp ~/lab/work/app/portal/target/portal.war /opt/apps/app1/ROOT.war
echo '<h1>Larkfield branch intranet</h1>' > /opt/apps/app2/ROOT/index.html
```

The name `ROOT` means the application answers at `/`.

**1.2 Add the hosts.**

```bash
sed -n '/<Engine/,/<\/Engine>/p' server-1-hosts.xml
cp server-1-hosts.xml /opt/tomcat/conf/server.xml
sudo systemctl restart tomcat
until curl -sf http://app1.lab.local:8080/health/live; do sleep 1; done
curl -s http://app1.lab.local:8080/ | grep -o '<title>.*</title>'
curl -s http://app2.lab.local:8080/
curl -s -H 'Host: unknown.example' http://localhost:8080/ | grep -o '<title>.*</title>'
```

**Expected** (after the configuration):

```
live
<title>Welcome · Larkfield portal</title>
<h1>Larkfield branch intranet</h1>
<title>Apache Tomcat/11.0.30</title>
```

All three requests went to the same address and port. Tomcat chose the site by the `Host` header, the name the browser asked for. A name it doesn't know goes to the `defaultHost`.

**Why it matters:** anyone can send any `Host` header. Make the default host something harmless, never an internal application.

## Exercise 2: nginx in front

A **reverse proxy** takes the visitors' connections and passes the requests on. It's the one place for HTTPS, redirects and limits, and Tomcat no longer faces the internet.

**2.1 The obvious configuration.**

```bash
cat nginx-1-plain.conf
cp nginx-1-plain.conf /etc/nginx/conf.d/portal.conf
sudo nginx -t
sudo systemctl start nginx
curl -s http://app1.lab.local/ | grep -o '<title>.*</title>'
```

**Expected:** `syntax is ok`, then `<title>Apache Tomcat/11.0.30</title>`. You asked for the portal and got Tomcat's default page. nginx called Tomcat as `127.0.0.1:8080`, so the name `app1.lab.local` was lost.

**2.2 Pass on what nginx knows.**

```bash
diff nginx-1-plain.conf nginx-2-headers.conf
cp nginx-2-headers.conf /etc/nginx/conf.d/portal.conf
sudo nginx -t && sudo systemctl reload nginx
until curl -s http://app1.lab.local/ | grep -o '<title>.*Larkfield.*</title>'; do sleep 1; done
curl -s --resolve app1.lab.local:80:$MYIP http://app1.lab.local/ | grep -o 'sees it.*'
```

**Expected:** the portal's title, then `127.0.0.1 · plain HTTP`. The right site, but the portal believes every visitor is `127.0.0.1`. (`--resolve` makes `curl` come in through the server's network address, as a real visitor does.)

| Header | Carries |
|---|---|
| `Host` | the name the visitor asked for |
| `X-Forwarded-For` | the visitor's address |
| `X-Forwarded-Proto` | `http` or `https`, as the visitor used it |

**2.3 Make Tomcat use them.** nginx sends the headers; Tomcat ignores them until the `RemoteIpValve` is there. The same file also closes port 8080 to the outside:

```bash
diff server-1-hosts.xml server-2-proxy.xml
cp server-2-proxy.xml /opt/tomcat/conf/server.xml
sudo systemctl restart tomcat
until curl -sf http://app1.lab.local/health/live; do sleep 1; done
curl -s --resolve app1.lab.local:80:$MYIP http://app1.lab.local/ | grep -o 'sees it.*'
curl -s -m 2 http://$MYIP:8080/ || echo "port 8080: no answer from outside"
```

**Expected:** your server's network address instead of `127.0.0.1`, then `port 8080: no answer from outside`.

**Why it matters:** the valve trusts these headers only from known proxies, by default private addresses and this server itself. Anyone else could write any address into the header. That's the second reason to close port 8080: a visitor who reaches Tomcat directly could pretend to be someone else in your logs.

While Tomcat restarted, nginx answered `502 Bad Gateway`: the proxy is fine, the server behind it isn't there. Remember that number for the break-fix.

## Exercise 3: HTTPS

**3.1 Make a certificate.** A real one comes from a certificate authority. For the lab you sign your own:

```bash
openssl req -x509 -newkey rsa:2048 -nodes -days 30 \
  -subj "/O=Larkfield lab/CN=app1.lab.local" \
  -addext "subjectAltName=DNS:app1.lab.local,DNS:app2.lab.local" \
  -keyout /etc/pki/tls/lab/portal.key -out /etc/pki/tls/lab/portal.crt 2>/dev/null
ls -l /etc/pki/tls/lab
openssl x509 -in /etc/pki/tls/lab/portal.crt -noout -enddate -ext subjectAltName
```

**Expected:** `portal.crt` (the certificate, public) and `portal.key` (the private key, readable only by you: `-rw-------`), the end date, and both names. Browsers check the `subjectAltName` list, not the `CN`.

**3.2 Switch nginx to HTTPS and redirect the rest.**

```bash
cat nginx-3-tls.conf
cp nginx-3-tls.conf /etc/nginx/conf.d/portal.conf
sudo nginx -t && sudo systemctl reload nginx
until curl -sI http://app1.lab.local/account | grep Location; do sleep 1; done
curl -s https://app1.lab.local/ || echo "curl: not trusted (exit $?)"
```

**Expected:** `Location: https://app1.lab.local/account` (the redirect, status 301), then `curl: not trusted (exit 60)`. nginx could read the key because its main process starts as root. `curl` refuses, as a browser would: nobody it trusts has signed this certificate.

**3.3 Trust it, and look at the result.**

```bash
CA=/etc/pki/tls/lab/portal.crt
curl -s --cacert $CA --resolve app1.lab.local:443:$MYIP https://app1.lab.local/ | grep -o 'sees it.*'
curl -sI --cacert $CA https://app1.lab.local/api/info | grep -iE '^HTTP|cookie'
```

**Expected:** your address with `· HTTPS`, then `HTTP/2 200` and a session cookie marked `Secure; HttpOnly`.

Tomcat received plain HTTP from nginx. Because of `X-Forwarded-Proto` it knows that the visitor uses HTTPS, marks the cookie `Secure`, and builds its links with `https://`.

Don't reach for `curl -k`: it switches the check off, so you would never notice a wrong certificate.

**3.4 Old protocol versions are refused.**

```bash
for v in tls1_1 tls1_2 tls1_3; do
  printf '%s  ' $v; echo | openssl s_client -connect app1.lab.local:443 -$v 2>/dev/null | grep -E '^New,|^CONNECTED' | tail -n 1
done
```

**Expected:** for `tls1_2` and `tls1_3` a line `New, TLSv1.x, Cipher is ...`; for `tls1_1` no cipher.

**The ticket is closed:** HTTPS for visitors, a redirect for old links, port 8080 closed, and real addresses in the log:

```bash
curl -s --cacert $CA --resolve app1.lab.local:443:$MYIP https://app1.lab.local/account -o /dev/null
until grep "^$MYIP.*GET /account" /opt/tomcat/logs/app1_access_log.$(date +%F).txt; do sleep 1; done | tail -n 1
```

**Expected** (after up to ten seconds): a line that starts with your server's address, not with `127.0.0.1`.

## Exercise 4: HTTPS in Tomcat itself

Some security policies want encryption right up to the application. Tomcat can do HTTPS too. It reads PEM files (the `.crt` and `.key` you have) or a **keystore**, one password-protected file that holds both.

**4.1 Make a PKCS12 keystore.** The password goes into `catalina.properties`, not into `server.xml`:

```bash
KS_PW=$(openssl rand -hex 12)
openssl pkcs12 -export -name portal -in /etc/pki/tls/lab/portal.crt -inkey /etc/pki/tls/lab/portal.key \
  -out /etc/pki/tls/lab/portal.p12 -passout "pass:$KS_PW"
chmod 640 /etc/pki/tls/lab/portal.p12
keytool -list -keystore /etc/pki/tls/lab/portal.p12 -storepass "$KS_PW" | grep portal
echo "portal.keystore.password=$KS_PW" >> /opt/tomcat/conf/catalina.properties
```

**Expected:** a line `portal, <date>, PrivateKeyEntry,`.

**4.2 Add the connector.**

```bash
sed -n '/HTTPS in Tomcat/,/<\/Connector>/p' server-3-tls.xml
cp server-3-tls.xml /opt/tomcat/conf/server.xml
sudo systemctl restart tomcat
until curl -sf --cacert $CA https://app1.lab.local:8443/health/live; do sleep 1; done
```

**Expected:** the connector with `SSLHostConfig`, then `live`.

| | HTTPS ends at the proxy | HTTPS ends in Tomcat |
|---|---|---|
| Certificates to renew | one place | every Tomcat |
| Between proxy and Tomcat | plain HTTP, fine on the same server | encrypted |
| Choose this when | proxy and Tomcat share a server or a trusted network | policy demands encryption all the way |

**4.3 Stretch: the same proxy with Apache httpd.**

```bash
cat httpd-portal.conf
sudo systemctl stop nginx
cp httpd-portal.conf /etc/httpd/conf.d/portal.conf
sudo httpd -t && sudo systemctl start httpd
curl -s --resolve app1.lab.local:8008:$MYIP http://app1.lab.local:8008/ | grep -o 'sees it.*'
sudo systemctl stop httpd; rm /etc/httpd/conf.d/portal.conf; sudo systemctl start nginx
```

**Expected:** `Syntax OK`, then your address. `ProxyPreserveHost On` is httpd's version of the `Host` line; httpd adds `X-Forwarded-For` by itself.

Why port 8008? **SELinux**, the server's extra guard, lets web servers open only ports on its list (80, 443, 8008, 8443 and a few more). On another port, such as 8081, httpd would not start.

## Break-fix challenge (15 minutes)

After a "small clean-up" the portal is down:

```bash
cp broken/nginx.conf /etc/nginx/conf.d/portal.conf
cp broken/server.xml /opt/tomcat/conf/server.xml
sudo systemctl restart tomcat; sudo systemctl reload nginx
until curl -sf -o /dev/null http://app1.lab.local:8080/health/live; do sleep 1; done
curl -s --cacert $CA -o /dev/null -w '%{http_code}\n' https://app1.lab.local/
```

There are **three** faults. Done when this prints your server's address and `HTTPS`:

```bash
curl -s --cacert $CA --resolve app1.lab.local:443:$MYIP https://app1.lab.local/ | grep -o 'sees it.*'
```

Useful: `sudo journalctl -u nginx -n 5 --no-pager`, `ss -ltn`, and reading both files from the visitor's side to Tomcat.

<details>
<summary>Solution</summary>

1. **`502 Bad Gateway`:** nginx calls port 8081, where nobody listens. `ss -ltn` shows Tomcat on 8080. Correct `proxy_pass`.
2. **`plain HTTP` although you used HTTPS:** the line `proxy_set_header X-Forwarded-Proto $scheme;` is missing. The page works, but the session cookie has lost its `Secure` mark. Nobody would have noticed until the next audit.
3. **Every visitor is `127.0.0.1`:** the valve in `server.xml` reads the header `X-Forwarded-IP`, which nobody sends. It must be `X-Forwarded-For`.

Only the first fault makes noise. The other two are found by checking what the application *sees*, not whether it answers.

```bash
sed -i -e 's/127.0.0.1:8081/127.0.0.1:8080/' \
       -e 's/^\( *\)proxy_set_header Host .*/&\n\1proxy_set_header X-Forwarded-Proto $scheme;/' /etc/nginx/conf.d/portal.conf
sed -i 's/X-Forwarded-IP/X-Forwarded-For/' /opt/tomcat/conf/server.xml
sudo nginx -t && sudo systemctl reload nginx && sudo systemctl restart tomcat; sleep 4
curl -s --cacert $CA --resolve app1.lab.local:443:$MYIP https://app1.lab.local/ | grep -o 'sees it.*'
```

</details>

## Clean up

```bash
sudo systemctl stop nginx
rm -f /etc/nginx/conf.d/portal.conf /etc/pki/tls/lab/portal.*
sed -i '/^portal.keystore.password=/d' /opt/tomcat/conf/catalina.properties
unset KS_PW
cp server-1-hosts.xml /opt/tomcat/conf/server.xml && sudo systemctl restart tomcat
```

Module 5 starts with `lab start m05`, which puts Tomcat back as installed with the portal deployed.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `502 Bad Gateway` | nginx can't reach Tomcat: stopped, still starting, or wrong port | `ss -ltn`, `proxy_pass` |
| Tomcat's default page instead of the portal | the `Host` header isn't passed on, or the name isn't in `server.xml` | `proxy_set_header Host $host;` |
| A redirect that never ends | the application redirects to HTTPS but believes it got HTTP | pass `X-Forwarded-Proto` and use the `RemoteIpValve` |
| `curl: (60) SSL certificate problem` | the certificate isn't signed by someone `curl` trusts | `--cacert` with the lab's certificate |
| httpd: `no listening sockets available` | SELinux doesn't allow that port | use a port from its list |
| nginx starts, the site is the Oracle Linux test page | no `server` block matches the name | check `server_name` |

## Day 1 recap

- One program (`CATALINA_HOME`), many instances (`CATALINA_BASE`), never as root.
- `server.xml` is read at start; applications and descriptors are picked up while Tomcat runs.
- "Started" is not "working". Check from the visitor's side.
- The WAR stays the same everywhere; what differs goes into the descriptor.
- A proxy hides the visitor unless you pass the headers **and** tell Tomcat to use them.

*End of Day 1, an e-mail from internal audit:* "We're reviewing the portal on Thursday. Who has access, and to what?" Module 5 starts with that question.
