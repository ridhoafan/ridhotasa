package migrations

import "embed"

// FS embeds all versioned SQLite migration files.
//
//go:embed *.sql
var FS embed.FS
