package lab.portal;

import jakarta.servlet.ServletContext;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.servlet.http.HttpSession;

import java.io.IOException;
import java.io.InputStream;
import java.io.PrintWriter;
import java.math.BigDecimal;
import java.net.InetAddress;
import java.math.RoundingMode;
import java.util.Properties;

/** Settings and the shared page layout. Every setting comes from the environment or a context parameter. */
final class Portal {
    private Portal() {}

    static String version() {
        Properties p = new Properties();
        try (InputStream in = Portal.class.getResourceAsStream("/portal.properties")) {
            if (in != null) p.load(in);
        } catch (IOException ignored) { }
        return p.getProperty("version", "unknown");
    }

    /** Environment variable first (containers, Kubernetes), then a context parameter (context.xml), then the default. */
    static String setting(ServletContext ctx, String env, String param, String dflt) {
        String v = System.getenv(env);
        if (v == null || v.isBlank()) v = ctx.getInitParameter(param);
        return (v == null || v.isBlank()) ? dflt : v.trim();
    }

    static String environment(ServletContext ctx) { return setting(ctx, "PORTAL_ENV", "portal.env", "dev"); }

    /** Which server answered: the jvmRoute (M08 cluster), else the host name (container, Pod). */
    static String node() {
        String route = System.getProperty("jvmRoute");
        if (route != null && !route.isBlank()) return route;
        try { return InetAddress.getLocalHost().getHostName(); } catch (IOException e) { return "unknown"; }
    }

    /** Counts this browser's page views in its session, so session stickiness and replication show (M08). */
    static int countVisit(HttpServletRequest req) {
        HttpSession s = req.getSession(true);
        Integer n = (Integer) s.getAttribute("visits");
        n = (n == null) ? 1 : n + 1;
        s.setAttribute("visits", n);
        return n;
    }

    /** Rupees with Indian digit grouping: 1,25,000.00 */
    static String inr(BigDecimal amount) {
        // java.text formats only one group size (1,25,000 needs 3 then 2), so group by hand
        String s = amount.setScale(2, RoundingMode.HALF_UP).abs().toPlainString();
        String whole = s.substring(0, s.indexOf('.')), frac = s.substring(s.indexOf('.'));
        StringBuilder b = new StringBuilder();
        int n = whole.length();
        for (int i = 0; i < n; i++) {
            int left = n - i;
            if (i > 0 && (left == 3 || (left > 3 && (left - 3) % 2 == 0))) b.append(',');
            b.append(whole.charAt(i));
        }
        return (amount.signum() < 0 ? "-" : "") + b + frac;
    }

    static String esc(Object o) {
        if (o == null) return "";
        return o.toString().replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;");
    }

    static PrintWriter page(HttpServletRequest req, HttpServletResponse resp, String title) throws IOException {
        resp.setContentType("text/html;charset=UTF-8");
        PrintWriter out = resp.getWriter();
        ServletContext ctx = req.getServletContext();
        String base = req.getContextPath();
        out.printf("""
            <!DOCTYPE html>
            <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
            <title>%s · Larkfield portal</title><link rel="stylesheet" href="%s/style.css"></head><body>
            <header><b>Larkfield Cooperative Bank</b> <span>portal</span>
            <nav><a href="%s/">Home</a> <a href="%s/account">My account</a> <a href="%s/contact">Contact us</a></nav></header>
            <main><h1>%s</h1>
            """, esc(title), base, base, base, base, esc(title));
        return out;
    }

    static void end(HttpServletRequest req, PrintWriter out) {
        ServletContext ctx = req.getServletContext();
        out.printf("""
            </main><footer>version %s · environment %s · served by %s · %s</footer></body></html>
            """, esc(version()), esc(environment(ctx)), esc(node()), esc(ctx.getServerInfo()));
    }
}
