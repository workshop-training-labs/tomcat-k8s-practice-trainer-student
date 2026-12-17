package lab.portal;

import jakarta.servlet.ServletContext;
import jakarta.servlet.ServletException;
import jakarta.servlet.annotation.WebServlet;
import jakarta.servlet.http.HttpServlet;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import java.io.IOException;
import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Statement;

/**
 * Endpoints for operations and the labs (plain text or JSON, no page layout):
 *   /health/live    200 while Tomcat can run the app at all (liveness, never touches the database)
 *   /health/ready   200 when the database answers, or when none is configured; 503 otherwise (readiness)
 *   /api/info       version, environment, node, session and database as JSON
 *   /work?ms=200    burns CPU for that long (HPA, load tests), at most 5000 ms
 *   /slow?ms=3000   waits that long holding a request thread (thread dumps, connector limits), at most 60000 ms
 *   /fail           throws an exception (error pages, stack traces in the logs)
 */
@WebServlet({"/health/live", "/health/ready", "/api/info", "/work", "/slow", "/fail"})
public class OpsServlet extends HttpServlet {
    @Override
    protected void doGet(HttpServletRequest req, HttpServletResponse resp) throws IOException, ServletException {
        resp.setHeader("Cache-Control", "no-store");
        switch (req.getServletPath()) {
            case "/health/live" -> text(resp, 200, "live");
            case "/health/ready" -> ready(req.getServletContext(), resp);
            case "/api/info" -> info(req, resp);
            case "/work" -> {
                long ms = param(req, "ms", 200, 5000), end = System.nanoTime() + ms * 1_000_000, x = 0;
                while (System.nanoTime() < end) x += Long.numberOfTrailingZeros(x + System.nanoTime());
                text(resp, 200, "worked " + ms + " ms on " + Portal.node() + (x == 42 ? "!" : ""));
            }
            case "/slow" -> {
                long ms = param(req, "ms", 3000, 60000);
                try { Thread.sleep(ms); } catch (InterruptedException e) { Thread.currentThread().interrupt(); }
                text(resp, 200, "waited " + ms + " ms on " + Portal.node());
            }
            case "/fail" -> throw new ServletException("Deliberate failure from /fail (for the error-page and logging labs)");
            default -> resp.sendError(404);
        }
    }

    private static void ready(ServletContext ctx, HttpServletResponse resp) throws IOException {
        try (Connection c = Db.connect(ctx)) {
            if (c == null) { text(resp, 200, "ready (no database configured)"); return; }
            try (Statement st = c.createStatement()) { st.execute("SELECT 1"); }
            text(resp, 200, "ready");
        } catch (SQLException e) {
            text(resp, 503, "not ready: database: " + e.getMessage());
        }
    }

    private static void info(HttpServletRequest req, HttpServletResponse resp) throws IOException {
        ServletContext ctx = req.getServletContext();
        int visits = Portal.countVisit(req);
        resp.setContentType("application/json;charset=UTF-8");
        resp.getWriter().printf(
            "{\"app\":\"portal\",\"version\":\"%s\",\"environment\":\"%s\",\"node\":\"%s\",\"session\":\"%s\",\"visits\":%d,\"database\":\"%s\",\"server\":\"%s\"}%n",
            json(Portal.version()), json(Portal.environment(ctx)), json(Portal.node()), json(req.getSession().getId()),
            visits, json(Db.mode(ctx).name().toLowerCase()), json(ctx.getServerInfo()));
    }

    private static long param(HttpServletRequest req, String name, long dflt, long max) {
        try { return Math.max(0, Math.min(max, Long.parseLong(req.getParameter(name)))); }
        catch (NumberFormatException e) { return dflt; }
    }

    private static void text(HttpServletResponse resp, int status, String body) throws IOException {
        resp.setStatus(status);
        resp.setContentType("text/plain;charset=UTF-8");
        resp.getWriter().println(body);
    }

    private static String json(String s) { return s == null ? "" : s.replace("\\", "\\\\").replace("\"", "\\\""); }
}
