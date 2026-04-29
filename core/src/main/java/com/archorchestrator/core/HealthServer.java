package com.archorchestrator.core;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.io.IOException;
import java.io.OutputStream;
import java.lang.management.ManagementFactory;
import java.lang.management.MemoryMXBean;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.Executors;

/**
 * Lightweight management HTTP surface using the JDK's built-in HttpServer
 * dispatched onto a virtual-thread executor. Exposes:
 *
 * <ul>
 *   <li>{@code GET /health}  — liveness, returns 200 if the JVM is alive</li>
 *   <li>{@code GET /readyz}  — readiness, returns 200 only when DB+Redis are reachable</li>
 *   <li>{@code GET /metrics} — minimal text/plain metrics for ad-hoc scraping</li>
 * </ul>
 */
public final class HealthServer {

    private static final Logger log = LoggerFactory.getLogger(HealthServer.class);

    private final int port;
    private final DataSourceFactory ds;
    private final RedisClientFactory rc;
    private HttpServer server;

    public HealthServer(final int port, final DataSourceFactory ds, final RedisClientFactory rc) {
        this.port = port;
        this.ds = ds;
        this.rc = rc;
    }

    public void start() throws IOException {
        server = HttpServer.create(new InetSocketAddress(port), 128);
        server.setExecutor(Executors.newVirtualThreadPerTaskExecutor());

        server.createContext("/health", this::handleHealth);
        server.createContext("/readyz", this::handleReady);
        server.createContext("/metrics", this::handleMetrics);
        server.createContext("/", this::handleRoot);

        server.start();
        log.info("HealthServer listening on :{}", port);
    }

    public void stop() {
        if (server != null) {
            log.info("Stopping HealthServer");
            server.stop(2);
        }
    }

    // -------------------------------------------------------------------------
    // Handlers
    // -------------------------------------------------------------------------

    private void handleHealth(final HttpExchange ex) throws IOException {
        respond(ex, 200, "text/plain", "OK\n");
    }

    private void handleReady(final HttpExchange ex) throws IOException {
        final boolean dbOk = ds.isAlive();
        final boolean redisOk = rc.isAlive();
        final int status = (dbOk && redisOk) ? 200 : 503;
        final String body = String.format("db=%s%nredis=%s%n",
                dbOk ? "up" : "down",
                redisOk ? "up" : "down");
        respond(ex, status, "text/plain", body);
    }

    private void handleMetrics(final HttpExchange ex) throws IOException {
        final MemoryMXBean mem = ManagementFactory.getMemoryMXBean();
        final long heapUsed = mem.getHeapMemoryUsage().getUsed();
        final long heapMax = mem.getHeapMemoryUsage().getMax();
        final long nonHeapUsed = mem.getNonHeapMemoryUsage().getUsed();
        final int procs = Runtime.getRuntime().availableProcessors();
        final long uptimeMs = ManagementFactory.getRuntimeMXBean().getUptime();

        final StringBuilder sb = new StringBuilder(512);
        sb.append("# HELP archo_uptime_seconds Process uptime in seconds.\n");
        sb.append("# TYPE archo_uptime_seconds counter\n");
        sb.append("archo_uptime_seconds ").append(uptimeMs / 1000.0).append('\n');
        sb.append("# TYPE archo_jvm_heap_used_bytes gauge\n");
        sb.append("archo_jvm_heap_used_bytes ").append(heapUsed).append('\n');
        sb.append("# TYPE archo_jvm_heap_max_bytes gauge\n");
        sb.append("archo_jvm_heap_max_bytes ").append(heapMax).append('\n');
        sb.append("# TYPE archo_jvm_nonheap_used_bytes gauge\n");
        sb.append("archo_jvm_nonheap_used_bytes ").append(nonHeapUsed).append('\n');
        sb.append("# TYPE archo_available_processors gauge\n");
        sb.append("archo_available_processors ").append(procs).append('\n');
        sb.append("# TYPE archo_db_up gauge\n");
        sb.append("archo_db_up ").append(ds.isAlive() ? 1 : 0).append('\n');
        sb.append("# TYPE archo_redis_up gauge\n");
        sb.append("archo_redis_up ").append(rc.isAlive() ? 1 : 0).append('\n');

        respond(ex, 200, "text/plain; version=0.0.4", sb.toString());
    }

    private void handleRoot(final HttpExchange ex) throws IOException {
        respond(ex, 200, "text/plain",
                "Arch-Orchestrator core\nendpoints: /health /readyz /metrics\n");
    }

    private static void respond(final HttpExchange ex, final int status,
                                 final String contentType, final String body) throws IOException {
        final byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", contentType);
        ex.getResponseHeaders().set("Cache-Control", "no-store");
        ex.sendResponseHeaders(status, bytes.length);
        try (OutputStream out = ex.getResponseBody()) {
            out.write(bytes);
        }
    }
}
