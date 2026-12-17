package lab.portal;

import jakarta.servlet.annotation.WebServlet;
import jakarta.servlet.http.HttpServlet;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import java.io.IOException;
import java.io.PrintWriter;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

/**
 * My account: balance and the last ten transactions from the database (tables in sql/schema.sql).
 * Signed in, it shows that user's account; not signed in, the demo customer's (M05 puts a login in front).
 */
@WebServlet("/account")
public class AccountServlet extends HttpServlet {
    private static final String DEMO_USER = "asha";

    @Override
    protected void doGet(HttpServletRequest req, HttpServletResponse resp) throws IOException {
        Portal.countVisit(req);
        String user = req.getRemoteUser() != null ? req.getRemoteUser() : DEMO_USER;
        PrintWriter out = Portal.page(req, resp, "My account");
        try (Connection c = Db.connect(req.getServletContext())) {
            if (c == null) {
                out.println("<p class=\"note\">No database configured: this is demo data.</p>");
                out.println("<p>Savings account LCB-0001 · balance <b>INR 1,25,000.00</b></p>");
            } else {
                statement(c, user, out);
            }
        } catch (SQLException e) {
            log("database error for " + user, e);
            resp.setStatus(HttpServletResponse.SC_SERVICE_UNAVAILABLE);
            out.printf("<p class=\"error\">The database is not available: %s</p>%n", Portal.esc(e.getMessage()));
        }
        Portal.end(req, out);
    }

    private void statement(Connection c, String user, PrintWriter out) throws SQLException {
        try (PreparedStatement ps = c.prepareStatement(
                "SELECT a.id, a.number, a.kind, a.balance FROM accounts a WHERE a.owner = ? ORDER BY a.number")) {
            ps.setString(1, user);
            try (ResultSet rs = ps.executeQuery()) {
                boolean any = false;
                while (rs.next()) {
                    any = true;
                    out.printf("<h2>%s account %s · balance INR %s</h2>%n",
                            Portal.esc(rs.getString("kind")), Portal.esc(rs.getString("number")), Portal.inr(rs.getBigDecimal("balance")));
                    transactions(c, rs.getLong("id"), out);
                }
                if (!any) out.printf("<p>No accounts for %s.</p>%n", Portal.esc(user));
            }
        }
    }

    private void transactions(Connection c, long account, PrintWriter out) throws SQLException {
        try (PreparedStatement ps = c.prepareStatement(
                "SELECT booked, description, amount FROM transactions WHERE account_id = ? ORDER BY booked DESC, id DESC LIMIT 10")) {
            ps.setLong(1, account);
            try (ResultSet rs = ps.executeQuery()) {
                out.println("<table><tr><th>Date</th><th>Description</th><th class=\"num\">Amount (INR)</th></tr>");
                while (rs.next()) {
                    out.printf("<tr><td>%s</td><td>%s</td><td class=\"num\">%s</td></tr>%n",
                            rs.getDate("booked"), Portal.esc(rs.getString("description")), Portal.inr(rs.getBigDecimal("amount")));
                }
                out.println("</table>");
            }
        }
    }
}
