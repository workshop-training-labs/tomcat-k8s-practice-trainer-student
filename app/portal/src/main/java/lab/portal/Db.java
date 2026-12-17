package lab.portal;

import jakarta.servlet.ServletContext;

import javax.naming.InitialContext;
import javax.naming.NamingException;
import javax.sql.DataSource;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.logging.Logger;

/**
 * How the portal reaches its database, in the order it tries:
 *   1. a connection pool from Tomcat, the JNDI resource java:comp/env/jdbc/portal (M07)
 *   2. one new connection for every request, from PORTAL_DB_URL / PORTAL_DB_USER / PORTAL_DB_PASSWORD
 *      (or the context parameters portal.db.url, .user, .password): the slow way the portal starts with
 *   3. no database: the pages show demo data and say so
 */
final class Db {
    private static final Logger LOG = Logger.getLogger("lab.portal.Db");
    private Db() {}

    enum Mode { POOL, PER_REQUEST, NONE }

    static Mode mode(ServletContext ctx) {
        if (pool() != null) return Mode.POOL;
        if (url(ctx) != null) return Mode.PER_REQUEST;
        return Mode.NONE;
    }

    static String describe(ServletContext ctx) {
        return switch (mode(ctx)) {
            case POOL -> "connection pool (JNDI jdbc/portal)";
            case PER_REQUEST -> "a new connection for every request (" + url(ctx) + ")";
            case NONE -> "none: demo data";
        };
    }

    /** A connection, or null when no database is configured. The caller closes it. */
    static Connection connect(ServletContext ctx) throws SQLException {
        DataSource ds = pool();
        if (ds != null) return ds.getConnection();
        String url = url(ctx);
        if (url == null) return null;
        LOG.info("Opening a new database connection to " + url);
        return DriverManager.getConnection(url,
                Portal.setting(ctx, "PORTAL_DB_USER", "portal.db.user", "portal"),
                Portal.setting(ctx, "PORTAL_DB_PASSWORD", "portal.db.password", ""));
    }

    private static String url(ServletContext ctx) {
        String u = Portal.setting(ctx, "PORTAL_DB_URL", "portal.db.url", "");
        return u.isEmpty() ? null : u;
    }

    private static DataSource pool() {
        try {
            return (DataSource) new InitialContext().lookup("java:comp/env/jdbc/portal");
        } catch (NamingException e) {
            return null;
        }
    }
}
