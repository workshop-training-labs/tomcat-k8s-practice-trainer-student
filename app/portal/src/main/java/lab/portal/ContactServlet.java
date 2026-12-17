package lab.portal;

import jakarta.servlet.annotation.WebServlet;
import jakarta.servlet.http.HttpServlet;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import java.io.IOException;
import java.io.PrintWriter;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.SQLException;

/** Contact us: a form that POSTs a message (stored in the database when there is one). Used for CSRF in M05. */
@WebServlet("/contact")
public class ContactServlet extends HttpServlet {
    @Override
    protected void doGet(HttpServletRequest req, HttpServletResponse resp) throws IOException {
        Portal.countVisit(req);
        PrintWriter out = Portal.page(req, resp, "Contact us");
        out.printf("""
            <form method="post" action="%s">
            <label>Your name <input name="name" required maxlength="80"></label>
            <label>Message <textarea name="message" required maxlength="1000"></textarea></label>
            <button>Send to my branch</button></form>
            """, Portal.esc(resp.encodeURL(req.getContextPath() + "/contact")));   // encodeURL lets Tomcat's CSRF filter add its token (M05)
        Portal.end(req, out);
    }

    @Override
    protected void doPost(HttpServletRequest req, HttpServletResponse resp) throws IOException {
        req.setCharacterEncoding("UTF-8");
        String name = trim(req.getParameter("name"), 80), message = trim(req.getParameter("message"), 1000);
        if (name.isEmpty() || message.isEmpty()) {
            resp.sendError(HttpServletResponse.SC_BAD_REQUEST, "Name and message are required");
            return;
        }
        String stored = "not stored (no database configured)";
        try (Connection c = Db.connect(req.getServletContext())) {
            if (c != null) {
                try (PreparedStatement ps = c.prepareStatement("INSERT INTO messages (name, message) VALUES (?, ?)")) {
                    ps.setString(1, name);
                    ps.setString(2, message);
                    ps.executeUpdate();
                    stored = "stored";
                }
            }
        } catch (SQLException e) {
            log("could not store a contact message", e);
            stored = "not stored (database error)";
        }
        log("contact message from " + name + ": " + stored);
        PrintWriter out = Portal.page(req, resp, "Thank you");
        out.printf("<p>Thank you, %s. Your branch will reply within one working day. Message %s.</p>%n",
                Portal.esc(name), stored);
        Portal.end(req, out);
    }

    private static String trim(String s, int max) {
        if (s == null) return "";
        s = s.strip();
        return s.length() > max ? s.substring(0, max) : s;
    }
}
