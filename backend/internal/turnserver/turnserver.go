package turnserver

import (
	"crypto/rand"
	"crypto/tls"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/pion/logging"
	"github.com/pion/turn/v4"
)

// Config configures the embedded pion/turn/v4 STUN/TURN server.
type Config struct {
	Enabled           bool
	PublicIP          string
	BindAddress       string
	Realm             string
	Secret            string
	Port              int
	TCPEnabled        bool
	TLSPort           int
	TLSCertFile       string
	TLSKeyFile        string
	MinPort           uint16
	MaxPort           uint16
	CredentialTTL     time.Duration
	IncludeGoogleSTUN bool
	Logger            *slog.Logger
}

// DefaultConfig returns sensible defaults for local dev and small VPS deployments.
func DefaultConfig() Config {
	return Config{
		Enabled:           true,
		PublicIP:          "127.0.0.1",
		BindAddress:       "0.0.0.0",
		Realm:             "ridhotasa.local",
		Port:              3478,
		TCPEnabled:        true,
		TLSPort:           5349,
		MinPort:           49152,
		MaxPort:           49252,
		CredentialTTL:     12 * time.Hour,
		IncludeGoogleSTUN: true,
	}
}

// MetricsSnapshot holds real-time TURN allocation & relay throughput metrics.
type MetricsSnapshot struct {
	ActiveAllocations int32
	TotalAllocations  uint64
	RxBps             int64
	TxBps             int64
	TotalBytesRx      uint64
	TotalBytesTx      uint64
}

// Server wraps an embedded pion/turn/v4 server with ephemeral TURN REST auth and atomic telemetry.
type Server struct {
	cfg      Config
	secret   string
	logger   *slog.Logger
	turnSrv  *turn.Server
	udpConn  net.PacketConn
	tcpLn    net.Listener
	tlsLn    net.Listener
	closeOne sync.Once

	activeAllocs atomic.Int32
	totalAllocs  atomic.Uint64
	bytesRx      atomic.Uint64
	bytesTx      atomic.Uint64

	rateMu      sync.Mutex
	lastSample  time.Time
	lastBytesRx uint64
	lastBytesTx uint64
	lastRxBps   int64
	lastTxBps   int64
}

// New creates and starts the embedded TURN/STUN server (or an inert config-only instance if Enabled is false).
func New(cfg Config) (*Server, error) {
	if cfg.PublicIP == "" {
		cfg.PublicIP = "127.0.0.1"
	}
	if cfg.BindAddress == "" {
		cfg.BindAddress = "0.0.0.0"
	}
	if cfg.Realm == "" {
		cfg.Realm = "ridhotasa.local"
	}
	if cfg.Port <= 0 {
		cfg.Port = 3478
	}
	if cfg.MinPort == 0 {
		cfg.MinPort = 49152
	}
	if cfg.MaxPort == 0 || cfg.MaxPort < cfg.MinPort {
		cfg.MaxPort = 49252
	}
	if cfg.CredentialTTL <= 0 {
		cfg.CredentialTTL = 12 * time.Hour
	}

	logger := cfg.Logger
	if logger == nil {
		logger = slog.Default()
	}

	secret := cfg.Secret
	if secret == "" {
		buf := make([]byte, 32)
		if _, err := rand.Read(buf); err != nil {
			return nil, fmt.Errorf("generate turn secret: %w", err)
		}
		secret = hex.EncodeToString(buf)
	}

	s := &Server{
		cfg:        cfg,
		secret:     secret,
		logger:     logger,
		lastSample: time.Now(),
	}

	if !cfg.Enabled {
		logger.Info("embedded TURN server disabled by config")
		return s, nil
	}

	relayIP := net.ParseIP(cfg.PublicIP)
	if relayIP == nil {
		return nil, fmt.Errorf("invalid TURN_PUBLIC_IP %q", cfg.PublicIP)
	}

	baseGen := &turn.RelayAddressGeneratorPortRange{
		RelayAddress: relayIP,
		Address:      cfg.BindAddress,
		MinPort:      cfg.MinPort,
		MaxPort:      cfg.MaxPort,
	}
	metricsGen := &metricsRelayAddressGenerator{
		inner:   baseGen,
		bytesRx: &s.bytesRx,
		bytesTx: &s.bytesTx,
	}

	listenAddr := net.JoinHostPort(cfg.BindAddress, strconv.Itoa(cfg.Port))
	udpConn, err := net.ListenPacket("udp4", listenAddr)
	if err != nil {
		return nil, fmt.Errorf("listen turn udp %s: %w", listenAddr, err)
	}
	s.udpConn = udpConn

	// Reflect actual port if cfg.Port was ephemeral (useful in tests).
	if ua, ok := udpConn.LocalAddr().(*net.UDPAddr); ok && ua.Port > 0 {
		s.cfg.Port = ua.Port
	}

	packetConfigs := []turn.PacketConnConfig{
		{
			PacketConn:            udpConn,
			RelayAddressGenerator: metricsGen,
		},
	}

	var listenerConfigs []turn.ListenerConfig
	if cfg.TCPEnabled {
		tcpAddr := net.JoinHostPort(cfg.BindAddress, strconv.Itoa(s.cfg.Port))
		tcpLn, tcpErr := net.Listen("tcp4", tcpAddr)
		if tcpErr != nil {
			_ = udpConn.Close()
			return nil, fmt.Errorf("listen turn tcp %s: %w", tcpAddr, tcpErr)
		}
		s.tcpLn = tcpLn
		listenerConfigs = append(listenerConfigs, turn.ListenerConfig{
			Listener:              tcpLn,
			RelayAddressGenerator: metricsGen,
		})
	}

	if cfg.TLSCertFile != "" && cfg.TLSKeyFile != "" && cfg.TLSPort > 0 {
		cert, certErr := tls.LoadX509KeyPair(cfg.TLSCertFile, cfg.TLSKeyFile)
		if certErr != nil {
			_ = s.closeListeners()
			return nil, fmt.Errorf("load turn tls cert: %w", certErr)
		}
		tlsAddr := net.JoinHostPort(cfg.BindAddress, strconv.Itoa(cfg.TLSPort))
		tlsLn, tlsErr := tls.Listen("tcp4", tlsAddr, &tls.Config{
			MinVersion:   tls.VersionTLS12,
			Certificates: []tls.Certificate{cert},
		})
		if tlsErr != nil {
			_ = s.closeListeners()
			return nil, fmt.Errorf("listen turn tls %s: %w", tlsAddr, tlsErr)
		}
		s.tlsLn = tlsLn
		listenerConfigs = append(listenerConfigs, turn.ListenerConfig{
			Listener:              tlsLn,
			RelayAddressGenerator: metricsGen,
		})
	}

	loggerFactory := logging.NewDefaultLoggerFactory()
	authLogger := loggerFactory.NewLogger("turn-auth")

	turnSrv, err := turn.NewServer(turn.ServerConfig{
		Realm:             cfg.Realm,
		AuthHandler:       turn.LongTermTURNRESTAuthHandler(secret, authLogger),
		PacketConnConfigs: packetConfigs,
		ListenerConfigs:   listenerConfigs,
		LoggerFactory:     loggerFactory,
		EventHandler: turn.EventHandler{
			OnAllocationCreated: func(srcAddr, dstAddr net.Addr, protocol, username, realm string, relayAddr net.Addr, requestedPort int) {
				active := s.activeAllocs.Add(1)
				s.totalAllocs.Add(1)
				s.logger.Debug("turn allocation created",
					"protocol", protocol,
					"username", username,
					"relay_addr", relayAddr.String(),
					"active_allocs", active,
				)
			},
			OnAllocationDeleted: func(srcAddr, dstAddr net.Addr, protocol, username, realm string) {
				active := s.activeAllocs.Add(-1)
				if active < 0 {
					s.activeAllocs.Store(0)
					active = 0
				}
				s.logger.Debug("turn allocation deleted",
					"protocol", protocol,
					"username", username,
					"active_allocs", active,
				)
			},
		},
	})
	if err != nil {
		_ = s.closeListeners()
		return nil, fmt.Errorf("start pion turn server: %w", err)
	}
	s.turnSrv = turnSrv

	logger.Info("embedded pion/turn/v4 server started",
		"public_ip", s.cfg.PublicIP,
		"port", s.cfg.Port,
		"tcp_enabled", s.cfg.TCPEnabled,
		"relay_ports", fmt.Sprintf("%d-%d", s.cfg.MinPort, s.cfg.MaxPort),
		"realm", s.cfg.Realm,
	)

	return s, nil
}

// Enabled reports whether the embedded TURN listener is active.
func (s *Server) Enabled() bool {
	return s.cfg.Enabled
}

// Port returns the active UDP/TCP listen port.
func (s *Server) Port() int {
	return s.cfg.Port
}

// PublicIP returns the advertised public/LAN IP.
func (s *Server) PublicIP() string {
	return s.cfg.PublicIP
}

// GenerateCredentials produces time-limited HMAC-SHA1 TURN REST credentials for a user.
func (s *Server) GenerateCredentials(userID int) (username, credential string, expiresAtMs int64, ttlSeconds int, err error) {
	ttl := s.cfg.CredentialTTL
	if ttl <= 0 {
		ttl = 12 * time.Hour
	}
	u, p, err := turn.GenerateLongTermTURNRESTCredentials(s.secret, strconv.Itoa(userID), ttl)
	if err != nil {
		return "", "", 0, 0, fmt.Errorf("generate turn rest credentials: %w", err)
	}

	expiresAtMs = time.Now().Add(ttl).UnixMilli()
	if parts := strings.SplitN(u, ":", 2); len(parts) == 2 {
		if sec, parseErr := strconv.ParseInt(parts[0], 10, 64); parseErr == nil && sec > 0 {
			expiresAtMs = sec * 1000
		}
	}

	return u, p, expiresAtMs, int(ttl.Seconds()), nil
}

// STUNURLs returns STUN server URLs advertised to clients.
func (s *Server) STUNURLs() []string {
	urls := make([]string, 0, 2)
	if s.cfg.Enabled {
		urls = append(urls, fmt.Sprintf("stun:%s:%d", s.cfg.PublicIP, s.cfg.Port))
	}
	if s.cfg.IncludeGoogleSTUN {
		urls = append(urls, "stun:stun.l.google.com:19302")
	}
	return urls
}

// TURNURLs returns TURN server URLs advertised to clients.
func (s *Server) TURNURLs() []string {
	if !s.cfg.Enabled {
		return nil
	}
	urls := []string{
		fmt.Sprintf("turn:%s:%d?transport=udp", s.cfg.PublicIP, s.cfg.Port),
	}
	if s.cfg.TCPEnabled {
		urls = append(urls, fmt.Sprintf("turn:%s:%d?transport=tcp", s.cfg.PublicIP, s.cfg.Port))
	}
	if s.tlsLn != nil && s.cfg.TLSPort > 0 {
		urls = append(urls, fmt.Sprintf("turns:%s:%d?transport=tcp", s.cfg.PublicIP, s.cfg.TLSPort))
	}
	return urls
}

// SnapshotMetrics returns active allocation count and relayed throughput in bits/sec.
func (s *Server) SnapshotMetrics() MetricsSnapshot {
	rxBytes := s.bytesRx.Load()
	txBytes := s.bytesTx.Load()

	s.rateMu.Lock()
	now := time.Now()
	dt := now.Sub(s.lastSample).Seconds()
	if dt >= 0.25 {
		if rxBytes >= s.lastBytesRx {
			s.lastRxBps = int64(float64(rxBytes-s.lastBytesRx) * 8.0 / dt)
		}
		if txBytes >= s.lastBytesTx {
			s.lastTxBps = int64(float64(txBytes-s.lastBytesTx) * 8.0 / dt)
		}
		s.lastBytesRx = rxBytes
		s.lastBytesTx = txBytes
		s.lastSample = now
	}
	rxBps := s.lastRxBps
	txBps := s.lastTxBps
	s.rateMu.Unlock()

	return MetricsSnapshot{
		ActiveAllocations: s.activeAllocs.Load(),
		TotalAllocations:  s.totalAllocs.Load(),
		RxBps:             rxBps,
		TxBps:             txBps,
		TotalBytesRx:      rxBytes,
		TotalBytesTx:      txBytes,
	}
}

// Close gracefully shuts down the TURN server and closes its sockets.
func (s *Server) Close() error {
	var closeErr error
	s.closeOne.Do(func() {
		if s.turnSrv != nil {
			if err := s.turnSrv.Close(); err != nil {
				closeErr = errors.Join(closeErr, err)
			}
		}
		if err := s.closeListeners(); err != nil {
			closeErr = errors.Join(closeErr, err)
		}
	})
	return closeErr
}

func (s *Server) closeListeners() error {
	var errs []error
	if s.udpConn != nil {
		if err := s.udpConn.Close(); err != nil && !errors.Is(err, net.ErrClosed) {
			errs = append(errs, err)
		}
		s.udpConn = nil
	}
	if s.tcpLn != nil {
		if err := s.tcpLn.Close(); err != nil && !errors.Is(err, net.ErrClosed) {
			errs = append(errs, err)
		}
		s.tcpLn = nil
	}
	if s.tlsLn != nil {
		if err := s.tlsLn.Close(); err != nil && !errors.Is(err, net.ErrClosed) {
			errs = append(errs, err)
		}
		s.tlsLn = nil
	}
	return errors.Join(errs...)
}

type metricsRelayAddressGenerator struct {
	inner   turn.RelayAddressGenerator
	bytesRx *atomic.Uint64
	bytesTx *atomic.Uint64
}

func (g *metricsRelayAddressGenerator) Validate() error {
	return g.inner.Validate()
}

func (g *metricsRelayAddressGenerator) AllocatePacketConn(network string, requestedPort int) (net.PacketConn, net.Addr, error) {
	conn, addr, err := g.inner.AllocatePacketConn(network, requestedPort)
	if err != nil {
		return nil, nil, err
	}
	return &trackedPacketConn{
		PacketConn: conn,
		bytesRx:    g.bytesRx,
		bytesTx:    g.bytesTx,
	}, addr, nil
}

func (g *metricsRelayAddressGenerator) AllocateConn(network string, requestedPort int) (net.Conn, net.Addr, error) {
	conn, addr, err := g.inner.AllocateConn(network, requestedPort)
	if err != nil {
		return nil, nil, err
	}
	return &trackedConn{
		Conn:    conn,
		bytesRx: g.bytesRx,
		bytesTx: g.bytesTx,
	}, addr, nil
}

type trackedPacketConn struct {
	net.PacketConn
	bytesRx *atomic.Uint64
	bytesTx *atomic.Uint64
}

func (t *trackedPacketConn) ReadFrom(p []byte) (int, net.Addr, error) {
	n, addr, err := t.PacketConn.ReadFrom(p)
	if n > 0 {
		t.bytesRx.Add(uint64(n))
	}
	return n, addr, err
}

func (t *trackedPacketConn) WriteTo(p []byte, addr net.Addr) (int, error) {
	n, err := t.PacketConn.WriteTo(p, addr)
	if n > 0 {
		t.bytesTx.Add(uint64(n))
	}
	return n, err
}

type trackedConn struct {
	net.Conn
	bytesRx *atomic.Uint64
	bytesTx *atomic.Uint64
}

func (t *trackedConn) Read(p []byte) (int, error) {
	n, err := t.Conn.Read(p)
	if n > 0 {
		t.bytesRx.Add(uint64(n))
	}
	return n, err
}

func (t *trackedConn) Write(p []byte) (int, error) {
	n, err := t.Conn.Write(p)
	if n > 0 {
		t.bytesTx.Add(uint64(n))
	}
	return n, err
}
