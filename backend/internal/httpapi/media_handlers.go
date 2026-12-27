package httpapi

import (
	"crypto/sha256"
	"encoding/hex"
	"image"
	_ "image/gif"
	"image/jpeg"
	_ "image/png"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"

	"ridhotasa/backend/internal/storage"
)

var allowedMIMEExtensions = map[string]string{
	"image/jpeg": ".jpg",
	"image/png":  ".png",
	"image/webp": ".webp",
	"image/gif":  ".gif",
	"audio/ogg":  ".ogg",
	"audio/mpeg": ".mp3",
	"audio/mp4":  ".m4a",
	"audio/aac":  ".aac",
	"audio/webm": ".webm",
	"audio/wav":  ".wav",
	"video/mp4":  ".mp4",
	"video/webm": ".webm",
}

func (s *Server) handleUploadMedia(w http.ResponseWriter, r *http.Request) {
	claims := claimsFromCtx(r.Context())
	r.Body = http.MaxBytesReader(w, r.Body, s.maxUploadBytes+(1<<20))

	if err := r.ParseMultipartForm(8 << 20); err != nil {
		writeError(w, http.StatusRequestEntityTooLarge, "file_too_large", "Ukuran file melebihi batas maksimal")
		return
	}
	file, header, err := r.FormFile("file")
	if err != nil {
		writeError(w, http.StatusBadRequest, "missing_file", "Field multipart 'file' diperlukan")
		return
	}
	defer file.Close()

	// Sniff magic bytes to verify real MIME type
	sniffBuf := make([]byte, 512)
	n, err := io.ReadFull(file, sniffBuf)
	if err != nil && err != io.EOF && err != io.ErrUnexpectedEOF {
		writeError(w, http.StatusBadRequest, "read_failed", "Gagal membaca file")
		return
	}
	sniffBuf = sniffBuf[:n]
	if n == 0 {
		writeError(w, http.StatusBadRequest, "empty_file", "File tidak boleh kosong")
		return
	}

	detected := strings.SplitN(http.DetectContentType(sniffBuf), ";", 2)[0]
	declared := strings.SplitN(strings.ToLower(strings.TrimSpace(header.Header.Get("Content-Type"))), ";", 2)[0]
	mimeType := resolveAllowedMIME(detected, declared, header.Filename)
	ext, ok := allowedMIMEExtensions[mimeType]
	if !ok {
		writeError(w, http.StatusUnsupportedMediaType, "unsupported_mime", "Jenis file tidak didukung ("+detected+")")
		return
	}

	now := time.Now().UTC()
	id := "med_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]
	relDir := filepath.Join(now.Format("2006"), now.Format("01"))
	absDir := filepath.Join(s.mediaDir, relDir)
	if err := os.MkdirAll(absDir, 0o755); err != nil {
		writeError(w, http.StatusInternalServerError, "storage_error", "Gagal menyiapkan penyimpanan media")
		return
	}

	relPath := filepath.Join(relDir, id+ext)
	absPath := filepath.Join(s.mediaDir, relPath)
	tmpPath := absPath + ".tmp"

	outFile, err := os.OpenFile(tmpPath, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "storage_error", "Gagal menyimpan file media")
		return
	}

	hasher := sha256.New()
	mw := io.MultiWriter(outFile, hasher)
	written1, err1 := mw.Write(sniffBuf)
	written2, err2 := io.Copy(mw, file)
	closeErr := outFile.Close()
	if err1 != nil || err2 != nil || closeErr != nil {
		_ = os.Remove(tmpPath)
		writeError(w, http.StatusInternalServerError, "write_failed", "Gagal menulis file media")
		return
	}
	totalSize := int64(written1) + written2
	if totalSize > s.maxUploadBytes {
		_ = os.Remove(tmpPath)
		writeError(w, http.StatusRequestEntityTooLarge, "file_too_large", "Ukuran file melebihi batas maksimal")
		return
	}
	if err := os.Rename(tmpPath, absPath); err != nil {
		_ = os.Remove(tmpPath)
		writeError(w, http.StatusInternalServerError, "commit_failed", "Gagal menyelesaikan unggahan media")
		return
	}

	var widthPtr, heightPtr *int
	var thumbRelPtr *string
	if strings.HasPrefix(mimeType, "image/") {
		wPx, hPx, thumbRel := generateImageMetaAndThumb(absPath, s.mediaDir, relDir, id)
		if wPx > 0 && hPx > 0 {
			widthPtr = &wPx
			heightPtr = &hPx
		}
		if thumbRel != "" {
			t := filepath.ToSlash(thumbRel)
			thumbRelPtr = &t
		} else {
			// Fallback thumbnail points to original for formats like WebP where stdlib decoder isn't registered
			t := filepath.ToSlash(relPath)
			thumbRelPtr = &t
		}
	}

	var durationPtr *int64
	if rawDur := r.FormValue("duration_ms"); rawDur != "" {
		if d, err := strconv.ParseInt(rawDur, 10, 64); err == nil && d >= 0 {
			durationPtr = &d
		}
	}

	rec := storage.MediaRecord{
		ID:           id,
		UploaderID:   claims.UserID,
		StoragePath:  filepath.ToSlash(relPath),
		ThumbPath:    thumbRelPtr,
		OriginalName: filepath.Base(header.Filename),
		MimeType:     mimeType,
		SizeBytes:    totalSize,
		SHA256:       hex.EncodeToString(hasher.Sum(nil)),
		Width:        widthPtr,
		Height:       heightPtr,
		DurationMs:   durationPtr,
		CreatedAt:    now.UnixMilli(),
	}
	if err := s.store.CreateMedia(r.Context(), rec); err != nil {
		_ = os.Remove(absPath)
		writeStoreError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, rec.ToAttachment())
}

func (s *Server) handleDownloadMedia(w http.ResponseWriter, r *http.Request) {
	s.serveMediaFile(w, r, false)
}

func (s *Server) handleDownloadMediaThumb(w http.ResponseWriter, r *http.Request) {
	s.serveMediaFile(w, r, true)
}

func (s *Server) serveMediaFile(w http.ResponseWriter, r *http.Request, thumb bool) {
	id := r.PathValue("id")
	rec, err := s.store.GetMediaByID(r.Context(), id)
	if err != nil {
		writeStoreError(w, err)
		return
	}

	rel := rec.StoragePath
	mimeType := rec.MimeType
	if thumb && rec.ThumbPath != nil && *rec.ThumbPath != "" {
		rel = *rec.ThumbPath
		if strings.HasSuffix(strings.ToLower(rel), ".jpg") {
			mimeType = "image/jpeg"
		}
	}

	fullPath := filepath.Join(s.mediaDir, filepath.FromSlash(rel))
	f, err := os.Open(fullPath)
	if err != nil {
		writeError(w, http.StatusNotFound, "media_missing", "File media tidak ditemukan")
		return
	}
	defer f.Close()

	info, err := f.Stat()
	if err != nil {
		writeError(w, http.StatusInternalServerError, "stat_failed", "Gagal membaca info file")
		return
	}

	w.Header().Set("Content-Type", mimeType)
	w.Header().Set("Cache-Control", "private, max-age=86400")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	http.ServeContent(w, r, rec.OriginalName, info.ModTime(), f)
}

func resolveAllowedMIME(detected, declared, filename string) string {
	if _, ok := allowedMIMEExtensions[detected]; ok {
		return detected
	}
	// Audio/video containers (m4a, ogg, mp4, webm) often sniff as application/octet-stream or video/mp4
	ext := strings.ToLower(filepath.Ext(filename))
	if _, ok := allowedMIMEExtensions[declared]; ok {
		return declared
	}
	switch ext {
	case ".m4a":
		return "audio/mp4"
	case ".aac":
		return "audio/aac"
	case ".ogg", ".opus":
		return "audio/ogg"
	case ".mp3":
		return "audio/mpeg"
	case ".wav":
		return "audio/wav"
	case ".mp4":
		return "video/mp4"
	case ".webm":
		if strings.HasPrefix(declared, "audio/") {
			return "audio/webm"
		}
		return "video/webm"
	case ".webp":
		return "image/webp"
	case ".jpg", ".jpeg":
		return "image/jpeg"
	case ".png":
		return "image/png"
	case ".gif":
		return "image/gif"
	}
	return detected
}

func generateImageMetaAndThumb(absPath, mediaRoot, relDir, id string) (int, int, string) {
	f, err := os.Open(absPath)
	if err != nil {
		return 0, 0, ""
	}
	defer f.Close()

	img, _, err := image.Decode(f)
	if err != nil {
		return 0, 0, ""
	}
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	if w <= 0 || h <= 0 {
		return 0, 0, ""
	}

	const maxDim = 480
	dstImg := img
	if w > maxDim || h > maxDim {
		var nw, nh int
		if w >= h {
			nw = maxDim
			nh = max(1, h*maxDim/w)
		} else {
			nh = maxDim
			nw = max(1, w*maxDim/h)
		}
		dst := image.NewRGBA(image.Rect(0, 0, nw, nh))
		for y := 0; y < nh; y++ {
			sy := b.Min.Y + y*h/nh
			for x := 0; x < nw; x++ {
				sx := b.Min.X + x*w/nw
				dst.Set(x, y, img.At(sx, sy))
			}
		}
		dstImg = dst
	}

	thumbRel := filepath.Join(relDir, id+"_thumb.jpg")
	thumbAbs := filepath.Join(mediaRoot, thumbRel)
	tf, err := os.OpenFile(thumbAbs, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		return w, h, ""
	}
	defer tf.Close()
	if err := jpeg.Encode(tf, dstImg, &jpeg.Options{Quality: 80}); err != nil {
		_ = os.Remove(thumbAbs)
		return w, h, ""
	}
	return w, h, thumbRel
}
