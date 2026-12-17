<%@ page import="java.util.*" %><%!
  static class Statement { byte[] pdf = new byte[200_000]; }           // one customer statement, 200 kB
  static final List<Statement> CACHE = new ArrayList<>();              // "we keep them, it's faster"
%><% CACHE.add(new Statement()); %>statements in memory: <%= CACHE.size() %>
