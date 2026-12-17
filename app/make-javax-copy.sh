#!/usr/bin/env bash
# make-javax-copy.sh - write app/portal-javax/: the portal as it was in the Tomcat 9 days (javax.servlet, Servlet 4.0).
# M03 migrates this copy to Jakarta EE and deploys it on Tomcat 11. Course maintainers run this after any change
# to app/portal, so the two never drift apart; students never need to run it.
set -euo pipefail
cd "$(dirname "$0")"
src=portal dst=portal-javax
rm -rf "$dst"
mkdir -p "$dst"
cp -r "$src/src" "$src/sql" "$dst/"

# Java sources: jakarta.servlet -> javax.servlet (javax.naming and javax.sql are plain Java SE, unchanged)
find "$dst/src" -name '*.java' -exec sed -i 's/\bjakarta\.servlet\b/javax.servlet/g' {} +

# web.xml: the Java EE 8 / Servlet 4.0 schema
sed -i \
  -e 's#xmlns="https://jakarta.ee/xml/ns/jakartaee"#xmlns="http://xmlns.jcp.org/xml/ns/javaee"#' \
  -e 's#xsi:schemaLocation="https://jakarta.ee/xml/ns/jakartaee https://jakarta.ee/xml/ns/jakartaee/web-app_6_1.xsd"#xsi:schemaLocation="http://xmlns.jcp.org/xml/ns/javaee http://xmlns.jcp.org/xml/ns/javaee/web-app_4_0.xsd"#' \
  -e 's#version="6.1"#version="4.0"#' \
  -e 's#(Jakarta EE 11, Servlet 6.1)#(Java EE 8, Servlet 4.0: the Tomcat 9 days)#' \
  "$dst/src/main/webapp/WEB-INF/web.xml"

# pom.xml: javax.servlet-api 4.0.1, Java 17, version 0.9, WAR name portal-javax.war
sed \
  -e 's#<artifactId>portal</artifactId>#<artifactId>portal-javax</artifactId>#' \
  -e 's#<name>portal</name>#<name>portal-javax</name>#' \
  -e 's#<revision>1.0</revision>#<revision>0.9</revision>#' \
  -e 's#<maven.compiler.release>25</maven.compiler.release>.*#<maven.compiler.release>17</maven.compiler.release>   <!-- the Tomcat 9 days -->#' \
  -e 's#<groupId>jakarta.servlet</groupId>#<groupId>javax.servlet</groupId>#' \
  -e 's#<artifactId>jakarta.servlet-api</artifactId>#<artifactId>javax.servlet-api</artifactId>#' \
  -e 's#<version>6.1.0</version>#<version>4.0.1</version>#' \
  -e 's#Tomcat 11 provides the Servlet 6.1 API#Tomcat 9 provided the Servlet 4.0 API#' \
  -e 's#<finalName>portal</finalName>#<finalName>portal-javax</finalName>#' \
  -e 's#^<!-- The portal: the course app.*#<!-- The portal as it was on Tomcat 9 (javax.servlet). Made by app/make-javax-copy.sh from app/portal: do not edit.#' \
  -e 's#^ *mvn -q package -Drevision=1.1 .*#     M03: build it, see it fail on Tomcat 11, migrate it to Jakarta EE. -->#' \
  "$src/pom.xml" > "$dst/pom.xml"

if grep -rq 'jakarta\.' "$dst/src" "$dst/pom.xml"; then
  echo "FAIL  jakarta references left in $dst:"; grep -rn 'jakarta\.' "$dst/src" "$dst/pom.xml"; exit 1
fi
echo "PASS  $dst written from $src (javax.servlet, Servlet 4.0, Java 17, version 0.9)"
