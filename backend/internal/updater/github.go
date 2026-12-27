package updater

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"ridhotasa/backend/internal/storage"
)

type ghRelease struct {
	ID          int64     `json:"id"`
	TagName     string    `json:"tag_name"`
	Body        string    `json:"body"`
	PublishedAt time.Time `json:"published_at"`
	Assets      []ghAsset `json:"assets"`
}

type ghAsset struct {
	ID                 int64  `json:"id"`
	Name               string `json:"name"`
	Size               int64  `json:"size"`
	BrowserDownloadURL string `json:"browser_download_url"`
	URL                string `json:"url"`
}

type cachedGHAsset struct {
	asset       ghAsset
	sha256      string
	publishedAt time.Time
}

type githubProvider struct {
	repo   string
	token  string
	client *http.Client

	mu        sync.Mutex
	cached    *ghRelease
	cachedAt  time.Time
	assetByID map[string]cachedGHAsset
}

func newGitHubProvider(repo, token string) *githubProvider {
	return &githubProvider{
		repo:      repo,
		token:     token,
		client:    &http.Client{Timeout: 15 * time.Second},
		assetByID: make(map[string]cachedGHAsset),
	}
}

func (g *githubProvider) fetchLatest(ctx context.Context) (*ghRelease, error) {
	g.mu.Lock()
	if g.cached != nil && time.Since(g.cachedAt) < 5*time.Minute {
		rel := g.cached
		g.mu.Unlock()
		return rel, nil
	}
	g.mu.Unlock()

	endpoint := fmt.Sprintf("https://api.github.com/repos/%s/releases/latest", g.repo)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	if g.token != "" {
		req.Header.Set("Authorization", "Bearer "+g.token)
	}

	resp, err := g.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return nil, storage.ErrNotFound
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("github releases http %d", resp.StatusCode)
	}

	var rel ghRelease
	if err := json.NewDecoder(resp.Body).Decode(&rel); err != nil {
		return nil, err
	}

	g.mu.Lock()
	g.cached = &rel
	g.cachedAt = time.Now()
	g.mu.Unlock()
	return &rel, nil
}

func (g *githubProvider) Latest(ctx context.Context, platform string, currentCode int) (storage.ReleaseLatestResponse, error) {
	rel, err := g.fetchLatest(ctx)
	if err != nil {
		if err == storage.ErrNotFound {
			return storage.ReleaseLatestResponse{UpdateAvailable: false, Platform: platform}, nil
		}
		return storage.ReleaseLatestResponse{}, err
	}

	var matched *ghAsset
	var checksumAsset *ghAsset
	for i := range rel.Assets {
		a := &rel.Assets[i]
		low := strings.ToLower(a.Name)
		if strings.HasSuffix(low, ".sha256") || low == "checksums.txt" {
			checksumAsset = a
		}
		if platform == "android" && strings.HasSuffix(low, ".apk") {
			matched = a
		}
		if platform == "windows" && (strings.HasSuffix(low, ".exe") || strings.HasSuffix(low, ".zip")) {
			matched = a
		}
	}
	if matched == nil {
		return storage.ReleaseLatestResponse{UpdateAvailable: false, Platform: platform}, nil
	}

	sha := ""
	if checksumAsset != nil {
		sha = g.lookupSHA256(ctx, checksumAsset, matched.Name)
	}

	version := strings.TrimPrefix(rel.TagName, "v")
	versionCode := semverToCode(version)
	id := fmt.Sprintf("gh_%d", matched.ID)

	g.mu.Lock()
	g.assetByID[id] = cachedGHAsset{
		asset:       *matched,
		sha256:      sha,
		publishedAt: rel.PublishedAt,
	}
	g.mu.Unlock()

	downloadURL := "/api/releases/download/" + id
	if g.token == "" && matched.BrowserDownloadURL != "" {
		downloadURL = matched.BrowserDownloadURL
	}

	return storage.ReleaseLatestResponse{
		UpdateAvailable: versionCode > currentCode,
		ID:              id,
		Platform:        platform,
		Version:         version,
		VersionCode:     versionCode,
		Mandatory:       strings.Contains(strings.ToLower(rel.Body), "[mandatory]"),
		ReleaseNotes:    rel.Body,
		FileName:        matched.Name,
		SizeBytes:       matched.Size,
		SHA256:          sha,
		DownloadURL:     downloadURL,
		PublishedAt:     rel.PublishedAt.UnixMilli(),
	}, nil
}

func (g *githubProvider) OpenDownload(ctx context.Context, id string) (*DownloadHandle, error) {
	g.mu.Lock()
	entry, ok := g.assetByID[id]
	g.mu.Unlock()
	if !ok {
		return nil, storage.ErrNotFound
	}

	targetURL := entry.asset.BrowserDownloadURL
	if g.token != "" && entry.asset.URL != "" {
		targetURL = entry.asset.URL
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, targetURL, nil)
	if err != nil {
		return nil, err
	}
	if g.token != "" {
		req.Header.Set("Authorization", "Bearer "+g.token)
		req.Header.Set("Accept", "application/octet-stream")
	}

	resp, err := g.client.Do(req)
	if err != nil {
		return nil, err
	}
	if resp.StatusCode != http.StatusOK {
		_ = resp.Body.Close()
		return nil, fmt.Errorf("github asset download http %d", resp.StatusCode)
	}

	return &DownloadHandle{
		Stream:      resp.Body,
		FileName:    entry.asset.Name,
		SizeBytes:   entry.asset.Size,
		SHA256:      entry.sha256,
		ModTime:     entry.publishedAt,
		ContentType: "application/octet-stream",
	}, nil
}

func (g *githubProvider) lookupSHA256(ctx context.Context, checksumAsset *ghAsset, targetName string) string {
	targetURL := checksumAsset.BrowserDownloadURL
	if g.token != "" && checksumAsset.URL != "" {
		targetURL = checksumAsset.URL
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, targetURL, nil)
	if err != nil {
		return ""
	}
	if g.token != "" {
		req.Header.Set("Authorization", "Bearer "+g.token)
		req.Header.Set("Accept", "application/octet-stream")
	}
	resp, err := g.client.Do(req)
	if err != nil {
		return ""
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return ""
	}
	b, _ := io.ReadAll(io.LimitReader(resp.Body, 64*1024))
	for _, line := range strings.Split(string(b), "\n") {
		fields := strings.Fields(line)
		if len(fields) == 1 && len(fields[0]) == 64 {
			return strings.ToLower(fields[0])
		}
		if len(fields) >= 2 && strings.Contains(fields[1], targetName) && len(fields[0]) == 64 {
			return strings.ToLower(fields[0])
		}
	}
	return ""
}

func semverToCode(v string) int {
	v = strings.SplitN(v, "-", 2)[0]
	parts := strings.Split(v, ".")
	major, minor, patch := 0, 0, 0
	if len(parts) > 0 {
		major, _ = strconv.Atoi(parts[0])
	}
	if len(parts) > 1 {
		minor, _ = strconv.Atoi(parts[1])
	}
	if len(parts) > 2 {
		patch, _ = strconv.Atoi(parts[2])
	}
	return major*10000 + minor*100 + patch
}
