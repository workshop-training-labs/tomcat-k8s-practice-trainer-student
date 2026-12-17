# M5 · Security hardening

You put a login in front of the accounts, protect visitors' browsers, limit the Manager to the admin network, and remove what an attacker would look for first. An audit script proves it, before and after.

> **Ticket LB-105** · from: internal audit
>
> "Who can log in to the portal and the Manager app, from where, and how do you know?"
>
> **Done when:** customers sign in with a user from the database, the Manager answers only to the admin network, the defaults are gone, and `./audit.sh` reports no open points (Exercise 4).

**Time:** about 80 minutes (Exercise 1: 25 min, Exercise 2: 15 min, Exercise 3: 10 min, Exercise 4: 15 min, break-fix: 15 min).

**You need:** the portal on Tomcat and its database. `lab start m05` provides both. The database is PostgreSQL in a container; containers are the topic of Day 3, today it's just "the bank's database".

## Before you start

```bash
lab update
lab start m05
cd ~/lab/work/m05
MYIP=$(hostname -I | cut -d' ' -f1)
P=http://localhost:8080/portal
./audit.sh
```

**Expected:** six open points. This is your evidence of "before":

```
OPEN  account page asks for a login                  anyone can read it
OPEN  example applications removed                   /examples/ answers 200
OK    Manager limited by address                     refused from 10.0.1.188
OPEN  version number hidden                          shown on error pages
OPEN  shutdown port closed                           8005 is open
OPEN  browser protection headers                     no X-Frame-Options
OPEN  forms from other sites refused                 POST answers 200
open points: 6
```

Stay in this terminal: `MYIP` and `P` are used all the way through.

## Exercise 1: A login for customers

Two questions, two words. **Authentication:** who are you? **Authorization:** what may you do? In Tomcat, a **realm** answers the first (it knows users, passwords and roles), and the application's `web.xml` answers the second (which role may open which page).

**1.1 Look at the users in the database.**

```bash
podman exec portal-db psql -U portal -d portal -c "select u.user_name, left(user_pass,16) as hash, role_name from users u join user_roles r using (user_name)"
/opt/tomcat/bin/digest.sh -a SHA-256 -s 0 -i 1 asha-2027 2>/dev/null | cut -c1-26
```

**Expected:**

```
 user_name |       hash       | role_name
-----------+------------------+-----------
 asha      | 19e15b8ea792213a | customer
 rahul     | 70fe2ec62bcbdbef | customer
 teller    | 49211a8eeae1417a | staff
(3 rows)

asha-2027:19e15b8ea792213a
```

The table holds a **hash** of each password, not the password. Tomcat hashes what the visitor types and compares. Both commands give the same start, `19e15b8e...`, so `asha-2027` is the right password.

**Why it matters:** SHA-256 without a *salt* (a random addition for each user) is the minimum, and fast to guess. For real customers use `SecretKeyCredentialHandler` with PBKDF2, or leave passwords to an identity provider.

**1.2 Tell the application what to protect.** You work on a copy of the portal's source code:

```bash
cp -r ~/lab/work/app/portal .
cp webapp/login.html webapp/login-failed.html portal/src/main/webapp/
sed -n '/<security-constraint>/,/<\/login-config>/p' web-1-login.xml
cp web-1-login.xml portal/src/main/webapp/WEB-INF/web.xml
( cd portal && mvn -o -q package )
```

| Part | Says |
|---|---|
| `security-constraint` | `/account` needs the role `customer` |
| `login-config` | ask with a page of our own (`FORM`), and show another one when it fails |

The login page is plain HTML. It must send the fields `j_username` and `j_password` to the address `j_security_check`, which Tomcat itself answers.

**1.3 Tell Tomcat where the users are.**

```bash
sed -n '/<Resource/,/<\/Realm>/p' portal.xml
cp /opt/dist/jdbc/postgresql-*.jar /opt/tomcat/lib/
. ~/.config/lab/portal-db.env
echo "portal.db.password=$PORTAL_DB_PASSWORD" >> /opt/tomcat/conf/catalina.properties
```

**Expected:** a `Resource` (how to reach the database) and two realms, one inside the other. The inner one reads the tables `users` and `user_roles`. The outer one, `LockOutRealm`, locks a user name for five minutes after five wrong passwords.

The driver goes into Tomcat's `lib`, because Tomcat itself opens this connection. The password goes into `catalina.properties`, so the descriptor can be shown and copied without it.

**1.4 Deploy and try it.**

```bash
rm /opt/tomcat/webapps/portal.war
while [ -d /opt/tomcat/webapps/portal ]; do sleep 1; done
cp portal/target/portal.war /opt/apps/
cp portal.xml /opt/tomcat/conf/Catalina/localhost/
sudo systemctl restart tomcat
until curl -sf $P/health/live; do sleep 1; done
curl -s $P/account | grep -o '<h1>.*</h1>'
```

**Expected:** `live`, then `<h1>Sign in</h1>`. You asked for the account page and got the login page.

Open <http://localhost:8080/portal/account> in the browser on your VM's desktop and sign in as `asha` with `asha-2027`. From the terminal, this function does what the browser does:

```bash
signin() {   # signin <user> <password>
  rm -f jar; curl -s -c jar -b jar -o /dev/null $P/account
  curl -s -c jar -b jar -L -w '\nstatus %{http_code}\n' --data-urlencode "j_username=$1" --data-urlencode "j_password=$2" \
    $P/j_security_check | grep -oE '<h1>.*</h1>|<h2>.*</h2>|status [0-9]+'
}
signin asha asha-2027
signin asha wrong
signin teller teller-2027
```

**Expected:**

```
<h1>My account</h1>
<h2>Savings account LCB-0001 · balance INR 1,25,000.00</h2>
<h2>Fixed deposit account LCB-0002 · balance INR 3,00,000.00</h2>
status 200
<h1>Sign-in failed</h1>
status 200
<h1>HTTP Status 403 – Forbidden</h1>
status 403
```

Three different answers: asha is known and allowed, a wrong password is unknown, and the teller is **known but not allowed**, because their role is `staff`.

**1.5 Guess passwords, and get locked out.**

```bash
for i in 1 2 3 4 5; do signin rahul guess$i > /dev/null; done
signin rahul rahul-2027
grep -h 'locked user' /opt/tomcat/logs/catalina.$(date +%F).log | tail -n 1
```

**Expected:** `Sign-in failed`, although the last password was right, and a log line `An attempt was made to authenticate the locked user [rahul]`. The visitor isn't told that the name is locked: that would tell an attacker that the name exists.

## Exercise 2: Protect the visitor's browser

**2.1 Try an attack.** A page on another site can contain a hidden form that sends something to the portal. The visitor's browser does it, and they never notice. This is **CSRF** (cross-site request forgery). `curl` plays the other site:

```bash
curl -s -d 'name=Asha&message=Please close my account' $P/contact | grep -o '<p>.*</p>'
```

**Expected:** `Thank you, Asha. ... Message stored.` The portal believed a form it never made.

**2.2 Add two filters.** A filter looks at every request before the application does:

```bash
diff web-1-login.xml web-2-filters.xml
cp web-2-filters.xml portal/src/main/webapp/WEB-INF/web.xml
( cd portal && mvn -o -q package )
cp portal/target/portal.war /opt/apps/
sudo systemctl restart tomcat
until curl -sf $P/health/live; do sleep 1; done
curl -s -o /dev/null -w 'foreign form: %{http_code}\n' -d 'name=Asha&message=Please close my account' $P/contact
```

**Expected:** `foreign form: 403`.

**2.3 The portal's own form still works.** Look at what its page now contains:

```bash
rm -f jar; ACTION=$(curl -s -c jar $P/contact | grep -o 'action="[^"]*"' | cut -d'"' -f2); echo "$ACTION"
curl -s -b jar -d 'name=Asha&message=Please call me' "http://localhost:8080$ACTION" | grep -o '<p>.*</p>'
curl -sI $P/ | grep -iE '^x-|^set-cookie'
```

**Expected** (the long number differs):

```
/portal/contact?org.apache.catalina.filters.CSRF_NONCE=EFBCFDAA6FD0463AC1C9C1737168DC17
<p>Thank you, Asha. Your branch will reply within one working day. Message stored.</p>
X-Frame-Options: DENY
X-Content-Type-Options: nosniff
Set-Cookie: JSESSIONID=1047EAE550F43139E73C03EE0F179EC4; Path=/portal; HttpOnly; SameSite=Strict
```

The form carries a random number that only this visitor's session knows. The other site can't guess it.

| Line | Tells the browser |
|---|---|
| `X-Frame-Options: DENY` | never show this page inside another site's page |
| `X-Content-Type-Options: nosniff` | don't guess file types |
| `HttpOnly` | scripts may not read the session cookie |
| `SameSite=Strict` | send the cookie only with requests that start on our own pages |

With HTTPS (Module 4) you add `Secure` and the `Strict-Transport-Security` header.

## Exercise 3: The Manager, only from the admin network

Whoever controls the Manager can run any program as `tomcat`. A password alone isn't enough protection for that.

**3.1 Who is let in now?**

```bash
curl -s -o /dev/null -w 'from this server: %{http_code}\n' http://localhost:8080/manager/html
curl -s -o /dev/null -w "from $MYIP: %{http_code}\n" http://$MYIP:8080/manager/html
```

**Expected:** `401` from this server (sign in first), `403` from the network address (not from there, whoever you are). As installed, only the server itself is allowed.

**3.2 Let the admin network in.** In the lab, your own address plays the admin network:

```bash
sed "s#ADMIN_NETWORK#$MYIP/32#" manager.xml > /opt/tomcat/conf/Catalina/localhost/manager.xml
grep RemoteCIDRValve /opt/tomcat/conf/Catalina/localhost/manager.xml
until [ "$(curl -s -o /dev/null -w '%{http_code}' http://$MYIP:8080/manager/html)" = 401 ]; do sleep 1; done
curl -s -o /dev/null -w "from $MYIP: %{http_code}\n" http://$MYIP:8080/manager/html
```

**Expected** (after up to ten seconds): `401`. Now this address may try to sign in. `/32` means exactly one address; `10.0.1.0/24` would be a whole network of 256.

The rule is in a descriptor of its own, so it survives an upgrade of Tomcat. Behind a proxy, the valve sees the proxy's address unless you use the `RemoteIpValve` (Module 4).

## Exercise 4: Remove what an attacker looks for

**4.1 Less to attack.**

```bash
rm -r /opt/tomcat/webapps/{docs,examples,host-manager,ROOT}
sed -i -e 's/<Server port="8005"/<Server port="-1"/' \
  -e 's#^\( *\)</Host>#\1  <Valve className="org.apache.catalina.valves.ErrorReportValve" showReport="false" showServerInfo="false" />\n&#' /opt/tomcat/conf/server.xml
grep -E '<Server |ErrorReportValve' /opt/tomcat/conf/server.xml
sudo systemctl restart tomcat
until curl -sf $P/health/live; do sleep 1; done
```

**Expected:** `<Server port="-1" ...>` (no shutdown port) and the valve that hides the version, then `live`. `systemctl` can still stop Tomcat: it sends a signal and doesn't need the port.

**4.2 Show the evidence.**

```bash
./audit.sh | tee audit-$(date +%F).txt
```

**Expected:**

```
OK    account page asks for a login
OK    example applications removed
OK    Manager limited by address                     127.0.0.0/8,::1/128,10.0.1.188/32
OK    version number hidden
OK    shutdown port closed
OK    browser protection headers
OK    forms from other sites refused
open points: 0
```

**The ticket is closed.** Who can log in? The users in the table, with the role `customer`. From where? Anywhere for the portal, two named networks for the Manager. How do you know? You have a dated file that anyone can produce again.

**Why it matters:** a check that a script can repeat is worth more than a document that says "hardened". Run it after every change. Not covered here: patching. Most break-ins use a hole that was fixed months earlier, so subscribe to Tomcat's security announcements.

## Break-fix challenge (15 minutes)

The weekend team "improved" the security settings:

```bash
cp broken/web.xml portal/src/main/webapp/WEB-INF/web.xml
( cd portal && mvn -o -q package )
cp portal/target/portal.war /opt/apps/
cp broken/portal.xml /opt/tomcat/conf/Catalina/localhost/portal.xml
sudo systemctl restart tomcat
until curl -sf $P/health/live; do sleep 1; done
./audit.sh | grep OPEN
```

There are **three** faults: one in `web.xml`, two in `portal.xml`. Done when the audit has no open points **and** `signin asha asha-2027` shows asha's two accounts.

Compare what the settings say with what is in the database, and read the log:

```bash
signin asha asha-2027
grep -hE 'DataSourceRealm|PSQLException' /opt/tomcat/logs/localhost.$(date +%F).log | tail -n 3
podman exec portal-db psql -U portal -d portal -c '\dt'
```

<details>
<summary>Solution</summary>

1. **The account page is open to everybody.** `web.xml` protects `/accounts`, and the page is `/account`. Nothing in the log: a rule for an address that doesn't exist is not an error. Only a test that asks for the page *without* signing in finds it.
2. **No password is accepted.** The realm uses `SHA-512`, and the table holds SHA-256 hashes. Nothing in the log either: for Tomcat every password is simply wrong.
3. **The roles can't be read.** The realm looks in the table `user_role`, and it's called `user_roles`. The visitor again sees only `Sign-in failed`, but this time the log is clear: `Exception retrieving roles for [asha]` and `relation "user_role" does not exist`. You see it only after the second fault is fixed: before that, Tomcat never gets as far as the roles.

```bash
sed -i 's#<url-pattern>/accounts<#<url-pattern>/account<#' portal/src/main/webapp/WEB-INF/web.xml
( cd portal && mvn -o -q package ); cp portal/target/portal.war /opt/apps/
sed -i -e 's/SHA-512/SHA-256/' -e 's/userRoleTable="user_role"/userRoleTable="user_roles"/' /opt/tomcat/conf/Catalina/localhost/portal.xml
sudo systemctl restart tomcat
until curl -sf $P/health/live; do sleep 1; done
./audit.sh | tail -n 1
signin asha asha-2027
```

</details>

## Clean up

```bash
rm -f jar /opt/tomcat/conf/Catalina/localhost/{portal,manager}.xml
sed -i '/^portal.db.password=/d' /opt/tomcat/conf/catalina.properties
unset PORTAL_DB_PASSWORD
```

Leave the database running. `lab start m06` puts Tomcat back as installed, with the portal and without the login, so that the next modules can measure it.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| The login page comes back after every try | the realm can't reach the database, or the hash method is wrong | the log; `algorithm=` in the descriptor |
| `No suitable driver` in the log | the driver isn't in `/opt/tomcat/lib`, or Tomcat wasn't restarted | copy it, restart |
| `password authentication failed for user "portal"` | `portal.db.password` is missing or old in `catalina.properties` | 1.3 again |
| `408` or `400` after signing in | the login page was opened directly, not through `/account` | open `/account` |
| `403` on your own form | the page was opened before the restart, so its number is old | load the page again |
| Right password, still refused | the name is locked for five minutes | wait, or restart Tomcat |

**Next:** [Module 6](../m06/README.md): last night the portal hung, and nobody knows why.
