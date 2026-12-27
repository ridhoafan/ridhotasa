package updater

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/google/uuid"

	"ridhotasa/backend/internal/storage"
)

// Config configures the In-App Auto-Updater backend (selfhosted default or optional github upstream).
type Config struct {
	Mode            string // "selfhosted" (default) or "github"
	StorageDir      string // local folder for self-hosted release binaries
	GitHubRepo      string // e.g. "owner/repo" when Mode == "github"
	GitHubToken     string // optional PAT for private GitHub repos
	AdminToken      string // optional X-Admin-Token for CI/CD release uploads
	KeepPerPlatform int    // retention count per platform in selfhosted mode (default 5)
}

// PublishInput contains metadata for publishing a new release binary.
type PublishInput struct {
	Platform     string
	Version      string
	VersionCode  int
	Mandatory    bool
	ReleaseNotes string
	FileName     string
}

// DownloadHandle wraps either a local file (supports http.ServeContent Range) or a remote stream.
type DownloadHandle struct {
	File        *os.File
	Stream      io.ReadCloser
	FileName    string
	SizeBytes   int64
	SHA256      string
	ModTime     time.Time
	ContentType string
}

// Close closes whichever underlying reader is open.
func (h *DownloadHandle) Close() error {
	if h.File != nil {
		return h.File.Close()
	}
	if h.Stream != nil {
		return h.Stream.Close()
	}
	return nil
}

// Service manages release lookup, binary streaming download, and admin publishing.
type Service struct {
	store  *storage.Store
	cfg    Config
	github *githubProvider
	logger *slog.Logger
}

// NewService initializes the auto-updater service.
func NewService(store *storage.Store, cfg Config, logger *slog.Logger) (*Service, error) {
	if logger == nil {
		logger = slog.Default()
	}
	cfg.Mode = strings.ToLower(strings.TrimSpace(cfg.Mode))
	if cfg.Mode == "" {
		cfg.Mode = "selfhosted"
	}
	if cfg.KeepPerPlatform <= 0 {
		cfg.KeepPerPlatform = 5
	}
	if cfg.StorageDir == "" {
		cfg.StorageDir = filepath.Join("data", "releases")
	}
	if err := os.MkdirAll(cfg.StorageDir, 0o755); err != nil {
		return nil, fmt.Errorf("create release storage dir: %w", err)
	}

	svc := &Service{
		store:  store,
		cfg:    cfg,
		logger: logger,
	}
	if cfg.Mode == "github" && cfg.GitHubRepo != "" {
		svc.github = newGitHubProvider(cfg.GitHubRepo, cfg.GitHubToken)
	}
	return svc, nil
}

// ValidateAdminToken checks X-Admin-Token in constant time.
func (s *Service) ValidateAdminToken(token string) bool {
	if s.cfg.AdminToken == "" || token == "" {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(token), []byte(s.cfg.AdminToken)) == 1
}

// Latest returns the latest release metadata for a platform compared against currentCode.
func (s *Service) Latest(ctx context.Context, platform string, currentCode int) (storage.ReleaseLatestResponse, error) {
	platform = strings.ToLower(strings.TrimSpace(platform))
	if platform != "android" && platform != "windows" {
		return storage.ReleaseLatestResponse{}, fmt.Errorf("%w: platform must be android or windows", storage.ErrInvalidInput)
	}

	if s.cfg.Mode == "github" && s.github != nil {
		return s.github.Latest(ctx, platform, currentCode)
	}

	rec, err := s.store.GetLatestRelease(ctx, platform)
	if errors.Is(err, storage.ErrNotFound) {
		return storage.ReleaseLatestResponse{
			UpdateAvailable: false,
			Platform:        platform,
		}, nil
	}
	if err != nil {
		return storage.ReleaseLatestResponse{}, err
	}

	return storage.ReleaseLatestResponse{
		UpdateAvailable: rec.VersionCode > currentCode,
		ID:              rec.ID,
		Platform:        rec.Platform,
		Version:         rec.Version,
		VersionCode:     rec.VersionCode,
		Mandatory:       rec.Mandatory,
		ReleaseNotes:    rec.ReleaseNotes,
		FileName:        rec.FileName,
		SizeBytes:       rec.SizeBytes,
		SHA256:          rec.SHA256,
		DownloadURL:     "/api/releases/download/" + rec.ID,
		PublishedAt:     rec.CreatedAt,
	}, nil
}

// Publish streams an uploaded release binary atomically to disk, computes SHA-256, records in SQLite,
// and prunes old binaries beyond KeepPerPlatform.
func (s *Service) Publish(ctx context.Context, in PublishInput, body io.Reader) (storage.ReleaseRecord, error) {
	in.Platform = strings.ToLower(strings.TrimSpace(in.Platform))
	if in.Platform != "android" && in.Platform != "windows" {
		return storage.ReleaseRecord{}, fmt.Errorf("%w: platform must be android or windows", storage.ErrInvalidInput)
	}
	in.Version = strings.TrimSpace(in.Version)
	if in.Version == "" || in.VersionCode <= 0 {
		return storage.ReleaseRecord{}, fmt.Errorf("%w: version and positive version_code are required", storage.ErrInvalidInput)
	}
	cleanName := filepath.Base(strings.TrimSpace(in.FileName))
	if cleanName == "" || cleanName == "." || cleanName == "/" {
		ext := ".apk"
		if in.Platform == "windows" {
			ext = ".zip"
		}
		cleanName = fmt.Sprintf("ridhotasa-%s%s", in.Version, ext)
	}

	id := "rel_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]
	platDir := filepath.Join(s.cfg.StorageDir, in.Platform)
	if err := os.MkdirAll(platDir, 0o755); err != nil {
		return storage.ReleaseRecord{}, fmt.Errorf("mkdir platform release dir: %w", err)
	}

	relPath := filepath.Join(in.Platform, id+"_"+cleanName)
	finalPath := filepath.Join(s.cfg.StorageDir, relPath)
	tmpPath := finalPath + ".tmp"

	f, err := os.OpenFile(tmpPath, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		return storage.ReleaseRecord{}, fmt.Errorf("create temp release file: %w", err)
	}

	hasher := sha256.New()
	size, copyErr := io.Copy(io.MultiWriter(f, hasher), body)
	closeErr := f.Close()
	if copyErr != nil || closeErr != nil {
		_ = os.Remove(tmpPath)
		if copyErr != nil {
			return storage.ReleaseRecord{}, fmt.Errorf("write release file: %w", copyErr)
		}
		return storage.ReleaseRecord{}, fmt.Errorf("close release file: %w", closeErr)
	}
	if size == 0 {
		_ = os.Remove(tmpPath)
		return storage.ReleaseRecord{}, fmt.Errorf("%w: release file cannot be empty", storage.ErrInvalidInput)
	}
	if err := os.Rename(tmpPath, finalPath); err != nil {
		_ = os.Remove(tmpPath)
		return storage.ReleaseRecord{}, fmt.Errorf("commit release file: %w", err)
	}

	rec := storage.ReleaseRecord{
		ID:           id,
		Platform:     in.Platform,
		Version:      in.Version,
		VersionCode:  in.VersionCode,
		Mandatory:    in.Mandatory,
		ReleaseNotes: strings.TrimSpace(in.ReleaseNotes),
		FilePath:     filepath.ToSlash(relPath),
		FileName:     cleanName,
		SizeBytes:    size,
		SHA256:       hex.EncodeToString(hasher.Sum(nil)),
		CreatedAt:    time.Now().UnixMilli(),
	}
	if err := s.store.CreateRelease(ctx, rec); err != nil {
		_ = os.Remove(finalPath)
		return storage.ReleaseRecord{}, err
	}

	if pruned, err := s.store.PruneOldReleases(ctx, in.Platform, s.cfg.KeepPerPlatform); err == nil {
		for _, p := range pruned {
			_ = os.Remove(filepath.Join(s.cfg.StorageDir, filepath.FromSlash(p)))
		}
	}
	return rec, nil
}

// OpenDownload opens a release artifact for streaming download.
func (s *Service) OpenDownload(ctx context.Context, id string) (*DownloadHandle, error) {
	if s.cfg.Mode == "github" && s.github != nil && strings.HasPrefix(id, "gh_") {
		return s.github.OpenDownload(ctx, id)
	}

	rec, err := s.store.GetReleaseByID(ctx, id)
	if err != nil {
		return nil, err
	}
	fullPath := filepath.Join(s.cfg.StorageDir, filepath.FromSlash(rec.FilePath))
	f, err := os.Open(fullPath)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, storage.ErrNotFound
		}
		return nil, err
	}
	info, err := f.Stat()
	if err != nil {
		_ = f.Close()
		return nil, err
	}
	contentType := "application/octet-stream"
	if strings.HasSuffix(strings.ToLower(rec.FileName), ".apk") {
		contentType = "application/vnd.android.package-archive"
	} else if strings.HasSuffix(strings.ToLower(rec.FileName), ".zip") {
		contentType = "application/zip"
	}
	return &DownloadHandle{
		File:        f,
		FileName:    rec.FileName,
		SizeBytes:   rec.SizeBytes,
		SHA256:      rec.SHA256,
		ModTime:     info.ModTime(),
		ContentType: contentType,
	}, nil
}

// ListHistory returns stored releases (filtered by platform if provided).
func (s *Service) ListHistory(ctx context.Context, platform string) ([]storage.ReleaseRecord, error) {
	return s.store.ListReleases(ctx, strings.ToLower(strings.TrimSpace(platform)))
}
