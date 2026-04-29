package com.archorchestrator.core;

import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import javax.sql.DataSource;
import java.sql.Connection;

/**
 * Lazily-initialized HikariCP-backed JDBC pool against MariaDB. The pool is
 * tuned via env vars (see {@link AppConfig}) and exposes a lightweight
 * "is alive?" probe used by the readiness endpoint.
 */
public final class DataSourceFactory implements AutoCloseable {

    private static final Logger log = LoggerFactory.getLogger(DataSourceFactory.class);

    private final AppConfig config;
    private volatile HikariDataSource dataSource;

    public DataSourceFactory(final AppConfig config) {
        this.config = config;
    }

    public synchronized void initialize() {
        if (dataSource != null) {
            return;
        }
        final HikariConfig hc = new HikariConfig();
        hc.setPoolName("archo-db");
        hc.setJdbcUrl(String.format(
                "jdbc:mariadb://%s:%d/%s?useSSL=false&useUnicode=true&characterEncoding=utf8&connectionCollation=utf8mb4_unicode_ci",
                config.dbHost(), config.dbPort(), config.dbName()));
        hc.setUsername(config.dbUser());
        hc.setPassword(config.dbPassword());
        hc.setDriverClassName("org.mariadb.jdbc.Driver");
        hc.setMaximumPoolSize(config.dbPoolMax());
        hc.setMinimumIdle(config.dbPoolMin());
        hc.setConnectionTimeout(5_000);
        hc.setIdleTimeout(300_000);
        hc.setMaxLifetime(1_200_000);
        hc.setKeepaliveTime(60_000);
        hc.setLeakDetectionThreshold(30_000);
        hc.setValidationTimeout(2_000);
        hc.addDataSourceProperty("cachePrepStmts", "true");
        hc.addDataSourceProperty("prepStmtCacheSize", "512");
        hc.addDataSourceProperty("prepStmtCacheSqlLimit", "2048");
        hc.addDataSourceProperty("useServerPrepStmts", "true");
        hc.addDataSourceProperty("rewriteBatchedStatements", "true");

        log.info("Initializing HikariCP -> jdbc:mariadb://{}:{}/{} (min={}, max={})",
                config.dbHost(), config.dbPort(), config.dbName(),
                config.dbPoolMin(), config.dbPoolMax());

        this.dataSource = new HikariDataSource(hc);
    }

    public DataSource dataSource() {
        if (dataSource == null) {
            throw new IllegalStateException("DataSource not initialized");
        }
        return dataSource;
    }

    /** Cheap connectivity probe — used by /readyz. */
    public boolean isAlive() {
        if (dataSource == null) {
            return false;
        }
        try (Connection c = dataSource.getConnection()) {
            return c.isValid(2);
        } catch (Exception e) {
            log.debug("DB liveness probe failed", e);
            return false;
        }
    }

    @Override
    public void close() {
        if (dataSource != null && !dataSource.isClosed()) {
            log.info("Closing HikariCP pool");
            dataSource.close();
        }
    }
}
