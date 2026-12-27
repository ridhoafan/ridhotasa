package auth

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math/big"
	"strings"
	"time"
)

var (
	ErrInvalidToken = errors.New("invalid token")
	ErrExpiredToken = errors.New("token expired")
	ErrRevokedToken = errors.New("device session revoked")
)

// Claims represents the verified identity of an authenticated device session.
type Claims struct {
	UserID   int64  `json:"user_id"`
	DeviceID string `json:"device_id"`
	Role     string `json:"role"`
	Exp      int64  `json:"exp"` // Unix seconds
}

// SignAccessToken builds a compact HMAC-SHA256 signed token: <payload_b64url>.<sig_b64url>.
func SignAccessToken(claims Claims, secret []byte) (string, error) {
	raw, err := json.Marshal(claims)
	if err != nil {
		return "", err
	}
	payload := base64.RawURLEncoding.EncodeToString(raw)
	sig := computeHMAC(payload, secret)
	return payload + "." + base64.RawURLEncoding.EncodeToString(sig), nil
}

// ParseAccessToken validates HMAC signature and expiration without checking device revocation.
func ParseAccessToken(token string, secret []byte, now time.Time) (*Claims, error) {
	parts := strings.Split(token, ".")
	if len(parts) != 2 || parts[0] == "" || parts[1] == "" {
		return nil, ErrInvalidToken
	}
	gotSig, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return nil, ErrInvalidToken
	}
	wantSig := computeHMAC(parts[0], secret)
	if !hmac.Equal(gotSig, wantSig) {
		return nil, ErrInvalidToken
	}
	payloadBytes, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return nil, ErrInvalidToken
	}
	var c Claims
	if err := json.Unmarshal(payloadBytes, &c); err != nil {
		return nil, ErrInvalidToken
	}
	if (c.UserID != 1 && c.UserID != 2) || c.DeviceID == "" {
		return nil, ErrInvalidToken
	}
	if now.Unix() > c.Exp {
		return nil, ErrExpiredToken
	}
	return &c, nil
}

func computeHMAC(payload string, secret []byte) []byte {
	mac := hmac.New(sha256.New, secret)
	mac.Write([]byte(payload))
	return mac.Sum(nil)
}

// GenerateOpaqueToken generates a cryptographically random 32-byte token with prefix + SHA-256 hex digest.
func GenerateOpaqueToken(prefix string) (plain string, hashHex string, err error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", "", err
	}
	plain = prefix + base64.RawURLEncoding.EncodeToString(b)
	return plain, HashSHA256Hex(plain), nil
}

// HashSHA256Hex returns the lowercase SHA-256 hex digest of s.
func HashSHA256Hex(s string) string {
	sum := sha256.Sum256([]byte(s))
	return hex.EncodeToString(sum[:])
}

const pairingAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

// GeneratePairingCode creates an unambiguous 6-character uppercase code for 1-tap partner pairing.
func GeneratePairingCode() (string, error) {
	var b strings.Builder
	b.Grow(6)
	max := big.NewInt(int64(len(pairingAlphabet)))
	for i := 0; i < 6; i++ {
		n, err := rand.Int(rand.Reader, max)
		if err != nil {
			return "", err
		}
		b.WriteByte(pairingAlphabet[n.Int64()])
	}
	return b.String(), nil
}

// NormalizePairingCode cleans user input (trims whitespace/hyphens and uppercases).
func NormalizePairingCode(code string) string {
	s := strings.ToUpper(strings.TrimSpace(code))
	s = strings.ReplaceAll(s, "-", "")
	s = strings.ReplaceAll(s, " ", "")
	return s
}
