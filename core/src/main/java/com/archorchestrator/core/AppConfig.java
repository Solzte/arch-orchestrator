package com.archorchestrator.core;

/**
 * Immutable runtime configuration. Sourced exclusively from environment
 * variables — keeps the application 12-factor compliant and allows ops teams
 * to tune behaviour without rebuilding the image.
 */
public record AppConfig(
        String env,
        int httpPort,
        int gamePort,
        String dbHost,
        int dbPort,
        String dbName,
        String dbUser,
        String dbPassword,
        int dbPoolMax,
        int dbPoolMin,
        String redisHost,
        int redisPort,
        String redisPassword
) {

    public static AppConfig fromEnvironment() {
        return new AppConfig(
                env("APP_ENV", "production"),
                envInt("APP_HTTP_PORT", 8080),
                envInt("APP_GAME_PORT", 7777),
                envRequired("DB_HOST"),
                envInt("DB_PORT", 3306),
                env("DB_NAME", "archo"),
                envRequired("DB_USER"),
                envRequired("DB_PASSWORD"),
                envInt("DB_POOL_MAX", 50),
                envInt("DB_POOL_MIN", 10),
                envRequired("REDIS_HOST"),
                envInt("REDIS_PORT", 6379),
                envRequired("REDIS_PASSWORD")
        );
    }

    /** A copy of this config safe to log — secrets are replaced with asterisks. */
    public String redacted() {
        return "AppConfig{" +
                "env=" + env +
                ", httpPort=" + httpPort +
                ", gamePort=" + gamePort +
                ", db=" + dbUser + "@" + dbHost + ":" + dbPort + "/" + dbName +
                ", dbPool=" + dbPoolMin + ".." + dbPoolMax +
                ", redis=" + redisHost + ":" + redisPort +
                ", dbPassword=*****, redisPassword=*****" +
                '}';
    }

    private static String env(final String key, final String fallback) {
        final String v = System.getenv(key);
        return (v == null || v.isBlank()) ? fallback : v;
    }

    private static String envRequired(final String key) {
        final String v = System.getenv(key);
        if (v == null || v.isBlank()) {
            throw new IllegalStateException("Missing required environment variable: " + key);
        }
        return v;
    }

    private static int envInt(final String key, final int fallback) {
        final String v = System.getenv(key);
        if (v == null || v.isBlank()) {
            return fallback;
        }
        try {
            return Integer.parseInt(v.trim());
        } catch (NumberFormatException e) {
            throw new IllegalStateException("Invalid integer for " + key + ": " + v, e);
        }
    }
}
