package web

import (
	"embed"
	"io/fs"
)

//go:embed static/*
var embedded embed.FS

// StaticFS returns the embedded static web assets rooted at static/.
func StaticFS() (fs.FS, error) {
	return fs.Sub(embedded, "static")
}
