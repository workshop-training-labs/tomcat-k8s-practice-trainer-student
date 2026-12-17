# M3 · Deployment, the Manager app and the move to Jakarta

You build the Larkfield portal and deploy it in three ways. You bring an old `javax` copy back to life on Tomcat 11. Then you release a new version while customers are still using the old one.

> **Ticket LB-103** · from: the app developers
>
> "The portal still uses javax. Get it running on Tomcat 11, and let us ship a new version without stopping the old one."
>
> **Done when:** the migrated portal answers (Exercise 2), and versions 1.0 and 1.1 run side by side (Exercise 4).

**Time:** about 85 minutes (Exercise 1: 20 min, Exercise 2: 15 min, Exercise 3: 20 min, Exercise 4: 15 min, break-fix: 15 min).

**You need:** Tomcat on port 8080. Everything else comes from `lab start m03`.

## Before you start

```bash
lab update
lab start m03
cd ~/lab/work/m03
```

This puts Tomcat back as installed and copies the portal's source code to `~/lab/work/app`.

**Three words first.** A **servlet** is a Java class that answers web requests. A **web application** is a folder of servlets, pages and settings (`WEB-INF`). A **WAR** file is that folder in one zip file: what developers hand over, and what you deploy.

## Exercise 1: Build the portal and deploy it

**1.1 Build the WAR.** Maven compiles the code and packs the result:

```bash
cd ~/lab/work/app/portal
mvn -o -q package
ls -l target/portal.war
unzip -l target/portal.war | grep -E 'web.xml|HomeServlet|style.css'
```

**Expected:** `portal.war`, about 20 KB, with the compiled servlets under `WEB-INF/classes`. `-o` means offline: the libraries are already on this server.

**1.2 Deploy by copying.**

```bash
cp target/portal.war /opt/tomcat/webapps/
until curl -sf http://localhost:8080/portal/health/live; do sleep 1; done
curl -s http://localhost:8080/portal/api/info | jq
ls /opt/tomcat/webapps
```

**Expected:** `live`, then (your session differs):

```
{
  "app": "portal",
  "version": "1.0",
  "environment": "dev",
  "node": "vm10",
  "session": "A011DDFA3068E7BFBF6C15230AEA618F",
  "visits": 1,
  "database": "none",
  "server": "Apache Tomcat/11.0.30"
}
```

`webapps` now holds `portal.war` **and** a folder `portal`: Tomcat unpacked the file (`unpackWARs="true"`). Open <http://localhost:8080/portal/> in the browser on your VM's desktop to see the pages.

| | Packed (a WAR) | Exploded (a folder) |
|---|---|---|
| What you deliver | one file, easy to check and to roll back | many files |
| Half a deployment possible? | no | yes: some files new, some old |
| Use it for | every server | a developer's own machine |

**1.3 Undeploy by deleting.**

```bash
rm /opt/tomcat/webapps/portal.war
while [ -d /opt/tomcat/webapps/portal ]; do sleep 1; done
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8080/portal/
```

**Expected:** `404`. Tomcat noticed the missing WAR and removed the unpacked folder itself.

**1.4 Deploy with settings.** The same WAR must run in test and in production. What differs belongs in the descriptor:

```bash
cp target/portal.war /opt/apps/
cat ~/lab/work/m03/portal.xml
cp ~/lab/work/m03/portal.xml /opt/tomcat/conf/Catalina/localhost/
until curl -sf http://localhost:8080/portal/health/live; do sleep 1; done
curl -s http://localhost:8080/portal/api/info | jq -r .environment
```

**Expected:** `live`, then `production`. You didn't change or rebuild the WAR.

## Exercise 2: An application from the Tomcat 9 days

*In the story:* the developers find the portal's old source code, written for Tomcat 9.

**2.1 Build and deploy it.**

```bash
cd ~/lab/work/app/portal-javax
grep -h 'import javax.servlet' src/main/java/lab/portal/HomeServlet.java | head -2
mvn -o -q package
cp target/portal-javax.war /opt/tomcat/webapps/
until [ -d /opt/tomcat/webapps/portal-javax/WEB-INF ]; do sleep 1; done; sleep 2
curl -s -o /dev/null -w 'page: %{http_code}\n' http://localhost:8080/portal-javax/
curl -s -o /dev/null -w 'style sheet: %{http_code}\n' http://localhost:8080/portal-javax/style.css
```

**Expected:**

```
import javax.servlet.ServletContext;
import javax.servlet.annotation.WebServlet;
page: 404
style sheet: 200
```

This is the trap. The deployment **succeeds**, plain files are served, and every page is `404`. Tomcat 11 looks for classes marked `jakarta.servlet.annotation.WebServlet`, and the old classes are marked `javax...`. Tomcat doesn't recognise them as servlets, so it says nothing.

**2.2 Migrate it.** Apache's migration tool rewrites the package names inside the compiled WAR:

```bash
javax2jakarta target/portal-javax.war target/portal-migrated.war 2>&1 | tail -n 1
cp target/portal-migrated.war /opt/tomcat/webapps/portal-javax.war
until curl -sf http://localhost:8080/portal-javax/health/live; do sleep 1; done
curl -s http://localhost:8080/portal-javax/api/info | jq -r '.version, .server'
```

**Expected:** a line from the tool that the migration completed, then `live`, `0.9` and `Apache Tomcat/11.0.30`.

**Why it matters:** the tool needs only the WAR, so it also helps when the source code is lost. It's a bridge, not the destination: libraries inside the WAR may need a Jakarta version of their own, and the next build from source would bring `javax` back. The lasting fix is in the source: change the imports, the `web.xml` schema and the dependency version. The portal in `app/portal` is that version.

Not every `javax` moves: `javax.sql` and `javax.naming` belong to Java itself and stay as they are.

**2.3 Remove it.**

```bash
rm /opt/tomcat/webapps/portal-javax.war
while [ -d /opt/tomcat/webapps/portal-javax ]; do sleep 1; done
```

## Exercise 3: The Manager app

Copying files needs access to the server. The **Manager** does the same over HTTP, for people and for scripts.

**3.1 Nobody may use it yet.**

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8080/manager/text/list
```

**Expected:** `401`: sign in first. No user exists, because `conf/tomcat-users.xml` is empty as installed.

**3.2 Make a user for scripts.** The password is random and only for this lab server:

```bash
DEPLOY_PW=$(openssl rand -hex 12)
sed -i "s#^</tomcat-users>#  <user username=\"deployer\" password=\"$DEPLOY_PW\" roles=\"manager-script\" />\n</tomcat-users>#" /opt/tomcat/conf/tomcat-users.xml
sudo systemctl restart tomcat
until curl -sf -o /dev/null http://localhost:8080/portal/health/live; do sleep 1; done
curl -s -u "deployer:$DEPLOY_PW" http://localhost:8080/manager/text/list
curl -s -u "deployer:$DEPLOY_PW" -o /dev/null -w 'web pages: %{http_code}\n' http://localhost:8080/manager/html
```

**Expected:** `OK - Listed applications for virtual host [localhost]` with one line per application (address, state, sessions, name), then `web pages: 403`: signed in, but not allowed there.

| Role | Allows |
|---|---|
| `manager-gui` | the web pages (`/manager/html`) |
| `manager-script` | the text commands (`/manager/text`) |
| `manager-jmx` | reading and changing internals (`/manager/jmxproxy`) |
| `manager-status` | the status page only |
| `admin-gui`, `admin-script` | the **Host Manager**, which adds and removes virtual hosts |

Never give one user both `manager-gui` and `manager-script`: the text commands have no protection against a malicious web page that makes your signed-in browser send them.

The Manager also accepts requests only from this server. That rule is in `webapps/manager/META-INF/context.xml`, and Module 5 changes it.

**3.3 Stop, start, look.**

```bash
curl -s -u "deployer:$DEPLOY_PW" "http://localhost:8080/manager/text/stop?path=/portal"
curl -s -o /dev/null -w 'stopped: %{http_code}\n' http://localhost:8080/portal/
curl -s -u "deployer:$DEPLOY_PW" "http://localhost:8080/manager/text/start?path=/portal"
curl -s -o /dev/null -w 'started: %{http_code}\n' http://localhost:8080/portal/
```

**Expected:** `OK - Stopped application at context path [/portal]`, `stopped: 404`, `OK - Started application at context path [/portal]`, `started: 200`. The other applications never noticed.

**3.4 Make room for Exercise 4.** Remove the copy you deployed with the descriptor:

```bash
curl -s -u "deployer:$DEPLOY_PW" "http://localhost:8080/manager/text/undeploy?path=/portal"
ls /opt/apps/ /opt/tomcat/conf/Catalina/localhost/
```

**Expected:** `OK - Undeployed application at context path [/portal]`, and the descriptor is gone. The WAR in `/opt/apps` is still there: Tomcat deletes only what lies in its own folders.

## Exercise 4: Two versions side by side

A customer is halfway through a form when you release. With **parallel deployment**, they finish on the old version while new visitors get the new one.

**4.1 Deploy version 1.0 and start a session.** `curl -T` uploads the file. `-c` saves the session cookie, so `curl` can act as one returning customer:

```bash
cd ~/lab/work/app/portal
curl -s -u "deployer:$DEPLOY_PW" -T target/portal.war "http://localhost:8080/manager/text/deploy?path=/portal&version=1.0"
curl -s -c customer.txt http://localhost:8080/portal/api/info | jq -c '{version, visits}'
```

**Expected:**

```
OK - Deployed application at context path [/portal##1.0]
{"version":"1.0","visits":1}
```

**4.2 Release 1.1 without stopping 1.0.**

```bash
mvn -o -q package -Drevision=1.1
curl -s -u "deployer:$DEPLOY_PW" -T target/portal.war "http://localhost:8080/manager/text/deploy?path=/portal&version=1.1"
echo "returning customer:"; curl -s -b customer.txt http://localhost:8080/portal/api/info | jq -c '{version, visits}'
echo "new visitor:";        curl -s http://localhost:8080/portal/api/info | jq -c '{version, visits}'
ls /opt/tomcat/webapps | grep portal
```

**Expected:**

```
OK - Deployed application at context path [/portal##1.1]
returning customer:
{"version":"1.0","visits":2}
new visitor:
{"version":"1.1","visits":1}
portal##1.0
portal##1.0.war
portal##1.1
portal##1.1.war
```

Same address, two versions. Tomcat looks at the session cookie: a known session stays where it started, everyone else gets the highest version. The `##` in the file name marks the version.

Versions are compared as **text**, so `1.10` counts as lower than `1.9`. Use equal lengths, such as `001`, `002`, or a date.

**4.3 Retire the old version** when its last session has ended:

```bash
curl -s -u "deployer:$DEPLOY_PW" http://localhost:8080/manager/text/list | grep portal
curl -s -u "deployer:$DEPLOY_PW" "http://localhost:8080/manager/text/undeploy?path=/portal&version=1.0"
curl -s -b customer.txt http://localhost:8080/portal/api/info | jq -c '{version, visits}'
```

**Expected:** the list shows how many sessions each version has. After the undeploy, the returning customer is on 1.1 with `"visits":1`: you ended their session. In real life you wait until the count is 0, or set `undeployOldVersions="true"` on the `<Host>` and Tomcat does it for you.

**The ticket is closed:** the `javax` portal runs on Tomcat 11, and a release no longer stops anyone.

**Why it matters:** both versions share one JVM and one database. A release that changes a table in a way 1.0 can't read still breaks 1.0. Kubernetes' rolling updates (Module 18) solve the same problem with the same limit.

## Break-fix challenge (15 minutes)

The night shift deployed the portal again, "exactly as in the guide". It answers `404`.

```bash
curl -s -u "deployer:$DEPLOY_PW" "http://localhost:8080/manager/text/undeploy?path=/portal&version=1.1"
install -m 600 target/portal.war /opt/apps/portal.war
cp ~/lab/work/m03/broken/portal.xml /opt/tomcat/conf/Catalina/localhost/portal.xml
sed -i 's/roles="manager-script"/roles="manager-gui"/' /opt/tomcat/conf/tomcat-users.xml
sudo systemctl restart tomcat; sleep 4
curl -s -o /dev/null -w 'portal: %{http_code}\n' http://localhost:8080/portal/
curl -s -u "deployer:$DEPLOY_PW" -o /dev/null -w 'manager: %{http_code}\n' http://localhost:8080/manager/text/list
```

There are **three** faults. Done when the portal answers `200` and the `deployer` can list the applications again.

```bash
grep -h SEVERE -A 3 /opt/tomcat/logs/catalina.$(date +%F).log | tail -n 12
ls -l /opt/apps
```

<details>
<summary>Solution</summary>

1. **The descriptor points to a file that doesn't exist.** `docBase` says `portal-1.0.war`, the file is `portal.war`. The log names the missing path.
2. **Tomcat may not read the WAR.** With `-rw-------` only you can read it, and Tomcat runs as `tomcat`. The file is there, and Tomcat still can't use it. Give the group read access.
3. **The wrong role.** `manager-gui` opens the web pages, not the text commands: `403`, not `401`. The password was fine. Note the difference: `401` is "who are you?", `403` is "I know you, and no".

```bash
sed -i 's#portal-1.0.war#portal.war#' /opt/tomcat/conf/Catalina/localhost/portal.xml
chmod 640 /opt/apps/portal.war
sed -i 's/roles="manager-gui"/roles="manager-script"/' /opt/tomcat/conf/tomcat-users.xml
sudo systemctl restart tomcat; sleep 4
curl -s -o /dev/null -w 'portal: %{http_code}\n' http://localhost:8080/portal/
curl -s -u "deployer:$DEPLOY_PW" -o /dev/null -w 'manager: %{http_code}\n' http://localhost:8080/manager/text/list
```

</details>

## Clean up

```bash
rm -f customer.txt /opt/tomcat/conf/Catalina/localhost/portal.xml
sed -i '/username="deployer"/d' /opt/tomcat/conf/tomcat-users.xml
unset DEPLOY_PW
while curl -sf -o /dev/null http://localhost:8080/portal/; do sleep 1; done
rm -f /opt/apps/portal.war
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Everything in the application is `404`, the deployment said OK | a `javax` application on Tomcat 11 | migrate it (Exercise 2) |
| `404` and a `SEVERE` line about the descriptor | the `docBase` is wrong, or Tomcat can't read the file | check the path and `ls -l` |
| `401` from the Manager | unknown user or wrong password; the user file is read at start | restart Tomcat after editing `tomcat-users.xml` |
| `403` from the Manager | the role is wrong, or you aren't on this server | check `roles=` |
| `FAIL - Application already exists at path` | that path and version are deployed | undeploy first, or add `&update=true` |
| Maven: `Cannot access central in offline mode` | a library isn't on this server | tell your instructor |

**Next:** [Module 4](../m04/README.md) puts the portal behind a proxy, on HTTPS.
