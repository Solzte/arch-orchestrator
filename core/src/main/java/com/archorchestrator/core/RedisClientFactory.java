package com.archorchestrator.core;

import io.lettuce.core.RedisClient;
import io.lettuce.core.RedisURI;
import io.lettuce.core.api.StatefulRedisConnection;
import io.lettuce.core.api.sync.RedisCommands;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.time.Duration;

/**
 * Wraps a Lettuce {@link RedisClient} together with a long-lived multiplexed
 * connection. Lettuce is fully non-blocking and integrates cleanly with
 * Java 21 virtual threads.
 */
public final class RedisClientFactory implements AutoCloseable {

    private static final Logger log = LoggerFactory.getLogger(RedisClientFactory.class);

    private final AppConfig config;
    private volatile RedisClient client;
    private volatile StatefulRedisConnection<String, String> connection;

    public RedisClientFactory(final AppConfig config) {
        this.config = config;
    }

    public synchronized void initialize() {
        if (client != null) {
            return;
        }
        final RedisURI uri = RedisURI.Builder
                .redis(config.redisHost(), config.redisPort())
                .withPassword(config.redisPassword().toCharArray())
                .withTimeout(Duration.ofSeconds(2))
                .build();

        log.info("Initializing Redis client -> redis://{}:{}", config.redisHost(), config.redisPort());

        this.client = RedisClient.create(uri);
        this.connection = client.connect();
    }

    public StatefulRedisConnection<String, String> connection() {
        if (connection == null) {
            throw new IllegalStateException("Redis client not initialized");
        }
        return connection;
    }

    /** Cheap connectivity probe — used by /readyz. */
    public boolean isAlive() {
        if (connection == null) {
            return false;
        }
        try {
            final RedisCommands<String, String> cmd = connection.sync();
            return "PONG".equalsIgnoreCase(cmd.ping());
        } catch (Exception e) {
            log.debug("Redis liveness probe failed", e);
            return false;
        }
    }

    @Override
    public void close() {
        try {
            if (connection != null && connection.isOpen()) {
                connection.close();
            }
        } finally {
            if (client != null) {
                log.info("Shutting down Redis client");
                client.shutdown();
            }
        }
    }
}
