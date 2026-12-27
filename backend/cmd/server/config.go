package main

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// ServerConfig aggregates environment configuration for the single-binary ridhotasa server.
type ServerConfig struct {
	AppEnv         string
	HTTPAddr       string
	PublicBaseURL  string
	DataDir        string
	DBPath         string
	MediaDir       string
	MaxUploadBytes int64

	AuthSecret       string
	User1Username    string
	User1DisplayName string
	User1Password    string
	User2Username    string
	User2DisplayName string
	User2Password    string

	FCMCredentialsFile string

	UpdaterMode        string
	ReleasesDir        string
	GitHubRepo         string
	GitHubToken        string
	ReleaseAdminToken  string
	ReleaseKeepPerPlat int

	TURNEnabled       bool
	TURNPublicIP      string
	TURNBindAddress   string
	TURNRealm         string
	TURNSecret        string
	TURNPort          int
	TURNTCPEnabled    bool
	TURNTLSPort       int
	TURNTLSCertFile   string
	TURNTLSKeyFile    string
	TURNMinPort       uint16
	TURNMaxPort       uint16
	TURNCredentialTTL time.Duration
	TURNGoogleSTUN    bool

	AllowedOrigins []string
}

func loadConfigFromEnv() ServerConfig {
	appEnv := strings.ToLower(envStr("APP_ENV", "dev"))
	dataDir := envStr("DATA_DIR", "data")

	var origins []string
	if raw := strings.TrimSpace(os.Getenv("ALLOWED_ORIGINS")); raw != "" {
		for _, part := range strings.Split(raw, ",") {
			if p := strings.TrimSpace(part); p != "" {
				origins = append(origins, p)
			}
		}
	}

	return ServerConfig{
		AppEnv:         appEnv,
		HTTPAddr:       envStr("HTTP_ADDR", ":8080"),
		PublicBaseURL:  envStr("PUBLIC_BASE_URL", "http://127.0.0.1:8080"),
		DataDir:        dataDir,
		DBPath:         envStr("DB_PATH", filepath.Join(dataDir, "ridhotasa.db")),
		MediaDir:       envStr("MEDIA_DIR", filepath.Join(dataDir, "media")),
		MaxUploadBytes: envInt64("MAX_UPLOAD_MB", 50) * 1024 * 1024,

		AuthSecret:       envStr("AUTH_SECRET", "ridhotasa-dev-secret-change-in-prod"),
		User1Username:    envStr("USER1_USERNAME", "ridho"),
		User1DisplayName: envStr("USER1_DISPLAY_NAME", "Ridho"),
		User1Password:    envStr("USER1_PASSWORD", "ridho-dev"),
		User2Username:    envStr("USER2_USERNAME", "tasa"),
		User2DisplayName: envStr("USER2_DISPLAY_NAME", "Tasa"),
		User2Password:    envStr("USER2_PASSWORD", "tasa-dev"),

		FCMCredentialsFile: strings.TrimSpace(os.Getenv("FCM_CREDENTIALS_FILE")),

		UpdaterMode:        envStr("UPDATER_MODE", "selfhosted"),
		ReleasesDir:        envStr("RELEASES_DIR", filepath.Join(dataDir, "releases")),
		GitHubRepo:         strings.TrimSpace(os.Getenv("GITHUB_REPO")),
		GitHubToken:        strings.TrimSpace(os.Getenv("GITHUB_TOKEN")),
		ReleaseAdminToken:  strings.TrimSpace(os.Getenv("RELEASE_ADMIN_TOKEN")),
		ReleaseKeepPerPlat: envInt("RELEASE_KEEP_PER_PLATFORM", 5),

		TURNEnabled:       envBool("TURN_ENABLED", true),
		TURNPublicIP:      envStr("TURN_PUBLIC_IP", "127.0.0.1"),
		TURNBindAddress:   envStr("TURN_BIND_ADDRESS", "0.0.0.0"),
		TURNRealm:         envStr("TURN_REALM", "ridhotasa.local"),
		TURNSecret:        strings.TrimSpace(os.Getenv("TURN_SECRET")),
		TURNPort:          envInt("TURN_PORT", 3478),
		TURNTCPEnabled:    envBool("TURN_TCP_ENABLED", true),
		TURNTLSPort:       envInt("TURN_TLS_PORT", 5349),
		TURNTLSCertFile:   strings.TrimSpace(os.Getenv("TURN_TLS_CERT_FILE")),
		TURNTLSKeyFile:    strings.TrimSpace(os.Getenv("TURN_TLS_KEY_FILE")),
		TURNMinPort:       uint16(envInt("TURN_RELAY_MIN_PORT", 49152)),
		TURNMaxPort:       uint16(envInt("TURN_RELAY_MAX_PORT", 49252)),
		TURNCredentialTTL: time.Duration(envInt("TURN_CREDENTIAL_TTL_HOURS", 12)) * time.Hour,
		TURNGoogleSTUN:    envBool("TURN_INCLUDE_GOOGLE_STUN", true),

		AllowedOrigins: origins,
	}
}

func envStr(key, def string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return def
}

func envInt(key string, def int) int {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			return n
		}
	}
	return def
}

func envInt64(key string, def int64) int64 {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		if n, err := strconv.ParseInt(v, 10, 64); err == nil {
			return n
		}
	}
	return def
}

func envBool(key string, def bool) bool {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		if b, err := strconv.ParseBool(v); err == nil {
			return b
		}
	}
	return def
}
