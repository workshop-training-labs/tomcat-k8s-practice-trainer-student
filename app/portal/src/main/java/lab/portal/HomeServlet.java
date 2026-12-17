package lab.portal;

import jakarta.servlet.ServletContext;
import jakarta.servlet.annotation.WebServlet;
import jakarta.servlet.http.HttpServlet;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import java.io.IOException;
import java.io.PrintWriter;

/** The start page: who you are, which server answered, your session, the database the portal uses. */
@WebServlet("")
public class HomeServlet extends HttpServlet {
    @Override
    protected void doGet(HttpServletRequest req, HttpServletResponse resp) throws IOException {
        int visits = Portal.countVisit(req);
        ServletContext ctx = req.getServletContext();
        PrintWriter out = Portal.page(req, resp, "Welcome");
        String user = req.getRemoteUser();
        out.printf("""
            <p class="lead">Balances, statements and a line to your branch, online.</p>
            <table class="facts">
            <tr><th>Signed in as</th><td>%s</td></tr>
            <tr><th>Served by</th><td>%s</td></tr>
            <tr><th>Your session</th><td>%s · page view %d in this session</td></tr>
            <tr><th>Database</th><td>%s</td></tr>
            <tr><th>Your address (as the portal sees it)</th><td>%s%s</td></tr>
            </table>
            """,
            user == null ? "nobody (not signed in)" : Portal.esc(user),
            Portal.esc(Portal.node()),
            Portal.esc(req.getSession().getId()), visits,
            Portal.esc(Db.describe(ctx)),
            Portal.esc(req.getRemoteAddr()),
            req.isSecure() ? " · HTTPS" : " · plain HTTP");
        Portal.end(req, out);
    }
}
