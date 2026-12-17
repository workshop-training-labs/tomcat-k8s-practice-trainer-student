# The course app: the portal

One small Java web app runs through the whole course: you build it in M03, harden and tune it on Tomcat on Days 1-2,
put it in an image on Day 3, run it with its database on Day 4 and deploy it to Kubernetes on Day 5.

| Folder | What it is |
|---|---|
| `portal/` | The portal for Tomcat 11: Jakarta EE 11 (Servlet 6.1), Java 25. `mvn package` builds `target/portal.war` |
| `portal-javax/` | The same portal as it was on Tomcat 9 (`javax.servlet`, Servlet 4.0). M03 migrates it. Made from `portal/` by `make-javax-copy.sh`: don't edit it |
| `portal/sql/schema.sql` | The portal's PostgreSQL tables and demo data (accounts, statements, users and roles for the login in M05) |

## Build

```bash
cd ~/lab/work/app/portal
mvn -q package                    # target/portal.war, version 1.0
mvn -q package -Drevision=1.1     # the same WAR reporting version 1.1 (parallel deployment, rolling updates)
```

## Pages

| Path | What it shows |
|---|---|
| `/` | Who you are signed in as, which server answered, your session and page count, the database mode, your address and whether the request came over HTTPS |
| `/account` | Balance and the last ten transactions (the signed-in user's, or the demo customer's) |
| `/contact` | A form that posts a message to your branch (stored in the database when there is one) |
| `/health/live` | `live`: Tomcat can run the app (never touches the database) |
| `/health/ready` | `ready` when the database answers, or when none is set; `503` when it is set but down |
| `/api/info` | Version, environment, node, session and database mode as JSON |
| `/work?ms=200` | Burns CPU for that long (load tests, autoscaling), at most 5 s |
| `/slow?ms=3000` | Holds a request thread that long (thread dumps, connector limits), at most 60 s |
| `/fail` | Throws an exception (error pages, stack traces in the logs) |

## Settings

Each setting is read from an environment variable first (containers, Kubernetes), then from a context parameter
(a `<Parameter>` in the context descriptor, Day 1-2).

| Environment variable | Context parameter | Default | Meaning |
|---|---|---|---|
| `PORTAL_ENV` | `portal.env` | `dev` | Environment name shown in the footer |
| `PORTAL_DB_URL` | `portal.db.url` | none | JDBC URL, e.g. `jdbc:postgresql://localhost:5432/portal` |
| `PORTAL_DB_USER` | `portal.db.user` | `portal` | Database user |
| `PORTAL_DB_PASSWORD` | `portal.db.password` | empty | Database password |

## How the portal reaches the database

1. **A connection pool from Tomcat** (M07): when the context descriptor defines the JNDI resource `jdbc/portal`.
2. **A new connection for every request**: when only `PORTAL_DB_URL` is set. It works, and it is slow: the log shows
   `Opening a new database connection` on every page. That is the problem M07 fixes.
3. **No database**: the pages show demo data and say so.

The PostgreSQL JDBC driver goes in Tomcat's `lib/` folder, not in the WAR.

## Sessions

The portal keeps only a page counter in the session, and it is marked `<distributable/>`, so two Tomcats can share
sessions (M08). The home page shows the session ID and which server answered.
