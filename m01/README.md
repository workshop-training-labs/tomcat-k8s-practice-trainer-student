# M1 · Tomcat 11 architecture and installation

You look inside the Tomcat that is already on your server, then install a second one from the Apache download, give it its own configuration folder, and run it as a service that is not root.

> **Ticket LB-101** · from: the engagement lead
>
> "Before we move the portal, know the server it lands on. And no Tomcat runs as root here."
>
> **Done when:** a second Tomcat, installed from the Apache download, runs as a service under an ordinary user (Exercise 4).

**The story:** it's your first day on the Larkfield account. Ternwick Platform Services has just taken over the platform of Larkfield Cooperative Bank. The portal that every branch and customer uses runs on one old server. By Friday it will run on Kubernetes, and you'll have moved it there yourself. (Ternwick and Larkfield are made up.)

**Time:** about 75 minutes (Exercise 1: 10 min, Exercise 2: 15 min, Exercise 3: 20 min, Exercise 4: 15 min, break-fix: 15 min).

**You need:** your lab VM. Nothing else has to run first.

## Before you start

```bash
lab update
mkdir -p ~/lab/work && cp -rn ~/lab/course/m01 ~/lab/work/ && cd ~/lab/work/m01
```

`~/lab/course` is the read-only copy of the course. You work in `~/lab/work`, so an update never overwrites your files. Stay in `~/lab/work/m01` for the whole module.

## Exercise 1: Meet the server

**1.1 Start the Tomcat that came with the server.**

```bash
sudo systemctl start tomcat
systemctl is-active tomcat
until curl -s -o /dev/null http://localhost:8080/; do sleep 1; done
curl -sI http://localhost:8080/ | head -3
```

**Expected:**

```
active
HTTP/1.1 200
Content-Type: text/html;charset=UTF-8
```

`active` comes at once, but Tomcat needs a second or two before it answers. The `until` line waits for that.

**1.2 Which versions are these?**

```bash
/opt/tomcat/bin/version.sh 2>/dev/null | grep -E 'Server version|JVM Version|JVM Vendor'
```

**Expected:**

```
Server version: Apache Tomcat/11.0.30
JVM Version:    25.0.5.1+4-LTS-20
JVM Vendor:     Oracle Corporation
```

Tomcat is a Java program, so it always needs a JVM (the Java runtime). Tomcat 11 needs Java 17 or newer; this server has Oracle JDK 25.

**1.3 Who does it run as?**

```bash
ps -o user,pid -C java
systemctl cat tomcat | grep -E 'User|CATALINA|ExecStart'
```

**Expected** (your PID differs):

```
USER         PID
tomcat     10556
User=tomcat
Environment=CATALINA_HOME=/opt/tomcat
Environment=CATALINA_BASE=/opt/tomcat
ExecStart=/opt/tomcat/bin/catalina.sh run
```

**Why it matters:** a web server answers strangers. If someone finds a hole in an application, they get the rights of the user Tomcat runs as. As `tomcat` they can reach Tomcat's own files. As `root` they would own the server, and the database password on it.

**1.4 Which ports does it open?**

```bash
ss -ltn | grep -E ':8080|:8005'
```

**Expected:**

```
LISTEN 0      1      [::ffff:127.0.0.1]:8005             *:*
LISTEN 0      100                     *:8080             *:*
```

| Port | What it is | Who can reach it |
|---|---|---|
| 8080 | the HTTP connector: web requests | every network interface (`*`) |
| 8005 | the shutdown port: whoever sends the word `SHUTDOWN` stops Tomcat | only this server (`127.0.0.1`) |

## Exercise 2: The building blocks

Tomcat's structure is written down in one file, `server.xml`. Every element in it is an object in the running server.

**2.1 Read the structure without the comments.**

```bash
perl -0pe 's/<!--.*?-->//gs' /opt/tomcat/conf/server.xml | grep -E '<(Server|Service|Connector|Engine|Host|Valve)'
```

**Expected:**

```
<Server port="8005" shutdown="SHUTDOWN">
  <Service name="Catalina">
    <Connector port="8080" protocol="HTTP/1.1"
    <Engine name="Catalina" defaultHost="localhost">
      <Host name="localhost"  appBase="webapps"
        <Valve className="org.apache.catalina.valves.AccessLogValve" directory="logs"
```

| Element | What it does | A database comparison |
|---|---|---|
| **Server** | the whole Tomcat process | the instance |
| **Service** | ties connectors to one engine | — |
| **Connector** (Coyote) | listens on a port and speaks HTTP | the listener |
| **Engine** (Catalina) | takes each request and finds the right host | — |
| **Host** | one site name, with a folder of applications (`appBase`) | a database |
| **Context** | one web application | a schema |
| **Valve** | a step every request passes through, for example the access log | an audit trigger |

**Jasper** is the part that turns JSP pages into Java classes. You meet it in Module 2.

**2.2 Follow one request.** Ask for a page, then find it in the access log:

```bash
curl -s -o /dev/null http://localhost:8080/docs/
until grep 'GET /docs/ ' /opt/tomcat/logs/localhost_access_log.$(date +%F).txt; do sleep 1; done | tail -n 1
```

**Expected** (your time differs):

```
0:0:0:0:0:0:0:1 - - [17/Dec/2026:10:02:11 +0530] "GET /docs/ HTTP/1.1" 200 18290
```

The line can take up to ten seconds: Tomcat collects log lines in memory and writes them in one go. `0:0:0:0:0:0:0:1` is `localhost` written as an IPv6 address.

The **connector** on 8080 accepted the request. The **engine** looked at the host name and chose the host `localhost`. The host matched `/docs` to the **context** `docs`, a folder in `webapps`. The access-log **valve** wrote the line.

**2.3 The folders.**

```bash
ls /opt/tomcat
ls /opt/tomcat/webapps
```

**Expected:** among others `bin conf lib logs temp webapps work`, then `docs examples host-manager manager ROOT`.

| Folder | Holds |
|---|---|
| `bin` | start scripts (`catalina.sh`) |
| `lib` | Java libraries shared by Tomcat and every application |
| `conf` | `server.xml`, `web.xml`, `context.xml`, `tomcat-users.xml`, `logging.properties` |
| `webapps` | the applications; the folder name becomes the address (`docs` → `/docs`, `ROOT` → `/`) |
| `logs` | Tomcat's own logs and the access log |
| `work`, `temp` | compiled JSPs and temporary files: safe to lose |

**2.4 Why old applications don't run here.** Look at the package names in Tomcat's Servlet library:

```bash
unzip -l /opt/tomcat/lib/servlet-api.jar | grep 'HttpServlet.class'
unzip -p /opt/tomcat/lib/servlet-api.jar META-INF/MANIFEST.MF | grep -o 'jakarta.servlet;version="[0-9.]*"' | head -1
```

**Expected:**

```
    12775  02-01-1980 00:00   jakarta/servlet/http/HttpServlet.class
jakarta.servlet;version="6.1"
```

| Tomcat | Java needed | Platform | Package names |
|---|---|---|---|
| 9.0 | 8 or newer | Java EE 8 (Servlet 4.0) | `javax.servlet` |
| 10.1 | 11 or newer | Jakarta EE 10 (Servlet 6.0) | `jakarta.servlet` |
| **11.0** | **17 or newer** | **Jakarta EE 11 (Servlet 6.1)** | `jakarta.servlet` |

An application written for Tomcat 9 asks for `javax.servlet`, which is no longer there. Module 3 migrates one.

## Exercise 3: Install a second Tomcat

*In the story:* the next client needs the same stack, so you install Tomcat the way you would on any new server.

**3.1 Check the download before you trust it.** The Apache archive and its published checksum are already on the server:

```bash
ls /opt/dist/apache-tomcat-11*
( cd /opt/dist && sha512sum -c apache-tomcat-11*.sha512 )
```

**Expected:**

```
/opt/dist/apache-tomcat-11.0.30.tar.gz
/opt/dist/apache-tomcat-11.0.30.tar.gz.sha512
apache-tomcat-11.0.30.tar.gz: OK
```

`OK` means the file is exactly the one Apache published.

**3.2 Unpack it.** That is the whole installation:

```bash
mkdir -p tomcat-11
tar -xzf /opt/dist/apache-tomcat-11*.tar.gz -C tomcat-11 --strip-components=1
ls tomcat-11
```

**Expected:** `bin`, `conf`, `lib`, `logs`, `temp`, `webapps`, `work` and some text files.

**3.3 Start it, and read why it stops.** Predict first: the other Tomcat is still running. What will happen?

```bash
export CATALINA_HOME=~/lab/work/m01/tomcat-11
$CATALINA_HOME/bin/catalina.sh run 2>&1 | grep -E 'SEVERE|BindException|startup in'
```

**Expected** (it ends by itself after a few seconds):

```
17-Dec-2026 09:49:10.053 SEVERE [main] org.apache.catalina.util.LifecycleBase.handleSubClassException Failed to initialize component [Connector["http-nio-8080"]]
		Caused by: java.net.BindException: Address already in use
17-Dec-2026 09:49:10.483 INFO [main] org.apache.catalina.startup.Catalina.start Server startup in [427] milliseconds
17-Dec-2026 09:49:10.486 SEVERE [main] org.apache.catalina.core.StandardServer.await Failed to create server shutdown socket on address [localhost] and port [8005] (base port [8005] and offset [0])
	java.net.BindException: Address already in use
```

Two ports clash. Read the order: Tomcat could not open 8080 and **carried on anyway**, even reporting a successful start. Only the clash on 8005 made it stop. So "Server startup in ..." does not prove that Tomcat serves pages.

**3.4 One program, many instances.** You don't need a full copy of Tomcat for every instance. Tomcat reads two folders:

| Variable | Holds | Changes when |
|---|---|---|
| `CATALINA_HOME` | the program: `bin`, `lib` | you upgrade Tomcat |
| `CATALINA_BASE` | one instance: its `conf`, `webapps`, `logs`, `work`, `temp` | you configure or deploy |

Tomcat has a script that makes a new base:

```bash
$CATALINA_HOME/bin/makebase.sh ~/lab/work/m01/branch-a | head -1
ls branch-a
```

**Expected:**

```
Created CATALINA_BASE directory at /home/student/lab/work/m01/branch-a
bin  conf  lib  logs  temp  webapps  work
```

**3.5 Give the instance its own ports**, and a page to show:

```bash
sed -i -e 's/<Server port="8005"/<Server port="8105"/' \
       -e 's/<Connector port="8080"/<Connector port="8180"/' branch-a/conf/server.xml
diff tomcat-11/conf/server.xml branch-a/conf/server.xml
echo '<h1>Larkfield, instance branch-a</h1>' > branch-a/webapps/ROOT/index.html
```

**Expected:** exactly two changed lines, the shutdown port and the HTTP connector:

```
22c22
< <Server port="8005" shutdown="SHUTDOWN">
---
> <Server port="8105" shutdown="SHUTDOWN">
70c70
<     <Connector port="8080" protocol="HTTP/1.1"
---
>     <Connector port="8180" protocol="HTTP/1.1"
```

**Why it matters:** to upgrade Tomcat you unpack the new version next to the old one, point `CATALINA_HOME` at it and restart. The instance's configuration and applications stay where they are, and going back is the same step in reverse.

## Exercise 4: Run it as a service, not as root

Started from a terminal, Tomcat ends when you log out, and nobody restarts it when it crashes. **systemd** does both jobs. The server's own Tomcat has a *system* service, made by an administrator. Yours will be a *user* service: systemd runs it as you, and you need no root rights.

**4.1 Write the unit file.**

```bash
mkdir -p ~/.config/systemd/user
cat > ~/.config/systemd/user/tomcat-branch-a.service <<'UNIT'
[Unit]
Description=Tomcat 11 instance branch-a (port 8180)

[Service]
Environment=JAVA_HOME=/usr/lib/jvm/jdk-25-oracle-x64
Environment=CATALINA_HOME=%h/lab/work/m01/tomcat-11
Environment=CATALINA_BASE=%h/lab/work/m01/branch-a
ExecStart=%h/lab/work/m01/tomcat-11/bin/catalina.sh run
SuccessExitStatus=143
Restart=on-failure
RestartSec=2

[Install]
WantedBy=default.target
UNIT
```

| Line | Why |
|---|---|
| `catalina.sh run` | stays in the foreground, so systemd watches the real Java process (`startup.sh` would go to the background) |
| `%h` | your home folder |
| `SuccessExitStatus=143` | Java ends with 143 when it is asked to stop; that is a clean stop, not a failure |
| `Restart=on-failure` | start it again when it crashes, but not when someone stops it |

**4.2 Start it.**

```bash
systemctl --user daemon-reload
systemctl --user enable --now tomcat-branch-a
sleep 3; curl -s http://localhost:8180/
ps -o user,args -C java | grep -oE '^[a-z]+|catalina.base=[^ ]*'
```

**Expected:**

```
<h1>Larkfield, instance branch-a</h1>
tomcat
catalina.base=/opt/tomcat
student
catalina.base=/home/student/lab/work/m01/branch-a
```

Two Tomcats, two users, neither of them root.

**4.3 Crash it.** The `KILL` signal gives the process no chance to clean up:

```bash
systemctl --user show tomcat-branch-a -p MainPID -p NRestarts
systemctl --user kill -s KILL tomcat-branch-a
sleep 6
systemctl --user show tomcat-branch-a -p MainPID -p NRestarts
curl -s http://localhost:8180/
```

**Expected:** a new `MainPID`, `NRestarts` one higher, and the page answers again. Nobody was woken up.

**The ticket is closed:** a Tomcat from the Apache download runs as a service, under an ordinary user.

## Break-fix challenge (15 minutes)

A colleague "tidied up" the instance's configuration before going on leave. Put their file in place and restart:

```bash
cp branch-a/conf/server.xml good-server.xml
cp broken-server.xml branch-a/conf/server.xml
rm -f branch-a/logs/*
systemctl --user restart tomcat-branch-a; sleep 5
systemctl --user is-active tomcat-branch-a
curl -s -m 2 http://localhost:8180/ || echo "no answer on 8180"
```

Get the page on 8180 back by editing `branch-a/conf/server.xml`. Don't copy `good-server.xml` back: find the faults. There are **three**. Restart after each fix and read what Tomcat says.

Useful:

```bash
grep -hE 'SEVERE|SAXParseException;|BindException' branch-a/logs/catalina.*.log | tail -n 5
xmllint --noout branch-a/conf/server.xml
```

If systemd answers `Job ... failed` because you restarted many times in a row, run `systemctl --user reset-failed tomcat-branch-a` first.

<details>
<summary>Solution</summary>

1. **Broken XML.** The log says `The element type "Host" must be terminated by the matching end-tag "</Host>"`, with the line number; `xmllint` finds it without starting Tomcat. Add `</Host>` on its own line before `</Engine>`.
2. **Shutdown port 8005** belongs to the server's other Tomcat: `Failed to create server shutdown socket ... port [8005]`. Set `<Server port="8105"`. Note that the service was `inactive`, not `failed`: Tomcat ended with status 0, so `Restart=on-failure` did nothing.
3. **HTTP port 8080** is taken as well: `Failed to initialize component [Connector["http-nio-8080"]]`. Set `<Connector port="8180"`. With only this fault left, the service is `active` and still nobody answers on 8180. "The service is running" and "the site works" are two different checks.

```bash
sed -i -e 's#^    </Engine>#      </Host>\n    </Engine>#' \
       -e 's/<Server port="8005"/<Server port="8105"/' \
       -e 's/<Connector port="8080"/<Connector port="8180"/' branch-a/conf/server.xml
xmllint --noout branch-a/conf/server.xml && systemctl --user reset-failed tomcat-branch-a
systemctl --user restart tomcat-branch-a; sleep 4
curl -s http://localhost:8180/
```

</details>

## Clean up

```bash
systemctl --user disable --now tomcat-branch-a
rm ~/.config/systemd/user/tomcat-branch-a.service
systemctl --user daemon-reload
unset CATALINA_HOME
cd ~/lab/work && rm -rf m01/tomcat-11 m01/branch-a
```

Leave the server's own Tomcat (port 8080) running: Module 2 configures it.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `curl: (7) Failed to connect` right after a start | Tomcat needs one to three seconds | wait and try again |
| `Address already in use` | another process has the port | `ss -ltn` shows the ports in use; change the port or stop the other one |
| The service is `active`, the page doesn't answer | the connector could not open its port, or you ask the wrong port | `grep SEVERE` in the instance's `logs/catalina.*.log` |
| The service is `inactive` right after a start | the shutdown port was taken: Tomcat ended by itself | give every instance its own `<Server port>` |
| `404` on `/` | nothing in `webapps/ROOT` | put an `index.html` there |
| `JAVA_HOME ... not defined` | no Java for this shell or service | check `Environment=JAVA_HOME` in the unit |

**Next:** [Module 2](../m02/README.md) goes through the configuration files.
