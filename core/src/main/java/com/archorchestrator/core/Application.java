package com.archorchestrator.core;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.util.concurrent.CountDownLatch;

/**
 * Arch-Orchestrator — JVM core entry point.
 *
 * <p>This is a placeholder implementation that boots the supporting subsystems
 * required by a high-concurrency multiplayer runtime:
 *
 * <ul>
 *   <li>HikariCP-backed connection pool to MariaDB</li>
 *   <li>Lettuce-based Redis client (Pub/Sub + key/value)</li>
 *   <li>Virtual-thread HTTP server for liveness/readiness probes</li>
 *   <li>Coordinated graceful shutdown</li>
 * </ul>
 *
 * <p>Real game/world logic should be plugged in by replacing or extending the
 * {@link HealthServer} and registering additional services in this class.
 */
public final class Application {

    private static final Logger log = LoggerFactory.getLogger(Application.class);

    private Application() {
        // utility entry-point
    }

    public static void main(final String[] args) {
        final long bootStartNs = System.nanoTime();
        log.info("Arch-Orchestrator core booting (java.version={}, vm={})",
                System.getProperty("java.version"),
                System.getProperty("java.vm.name"));

        final AppConfig config = AppConfig.fromEnvironment();
        log.info("Loaded configuration: {}", config.redacted());

        final DataSourceFactory dataSourceFactory = new DataSourceFactory(config);
        final RedisClientFactory redisFactory = new RedisClientFactory(config);

        // Resources are wired up but allowed to fail-fast: we want a crash on
        // misconfiguration rather than a half-running container that lies about
        // readiness.
        try {
            dataSourceFactory.initialize();
            redisFactory.initialize();
        } catch (RuntimeException e) {
            log.error("Fatal: dependency initialization failed", e);
            shutdown(dataSourceFactory, redisFactory);
            System.exit(70); // EX_SOFTWARE
            return;
        }

        final HealthServer health = new HealthServer(
                config.httpPort(),
                dataSourceFactory,
                redisFactory
        );

        final CountDownLatch terminationLatch = new CountDownLatch(1);

        Runtime.getRuntime().addShutdownHook(new Thread(() -> {
            log.info("Shutdown signal received — draining services");
            try {
                health.stop();
            } catch (Exception e) {
                log.warn("HealthServer stop raised", e);
            }
            shutdown(dataSourceFactory, redisFactory);
            terminationLatch.countDown();
        }, "archo-shutdown"));

        try {
            health.start();
        } catch (Exception e) {
            log.error("Fatal: HealthServer failed to start", e);
            shutdown(dataSourceFactory, redisFactory);
            System.exit(74); // EX_IOERR
            return;
        }

        final long bootMs = (System.nanoTime() - bootStartNs) / 1_000_000L;
        log.info("Arch-Orchestrator core READY in {} ms (http=:{}, game=:{})",
                bootMs, config.httpPort(), config.gamePort());

        try {
            terminationLatch.await();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
        log.info("Arch-Orchestrator core stopped cleanly");
    }

    private static void shutdown(final DataSourceFactory ds, final RedisClientFactory rc) {
        try {
            rc.close();
        } catch (Exception e) {
            log.warn("Redis client close raised", e);
        }
        try {
            ds.close();
        } catch (Exception e) {
            log.warn("DataSource close raised", e);
        }
    }
}
