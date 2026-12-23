package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

const mount = "/app/meals"

type resource struct {
	contentType string
	data        []byte
}
type api struct {
	s         *store
	resources map[string]resource
}

func routes(s *store, root string) (*api, error) {
	assets := map[string]resource{}
	for name, kind := range map[string]string{
		"index.html": "text/html; charset=utf-8", "bridge.html": "text/html; charset=utf-8",
		"style.css": "text/css; charset=utf-8", "app.js": "text/javascript; charset=utf-8",
		"sw.js": "text/javascript; charset=utf-8", "recovery.js": "text/javascript; charset=utf-8",
		"manifest.webmanifest": "application/manifest+json",
		"icon-192.png":         "image/png", "icon-512.png": "image/png",
		"apple-touch-icon-120.png": "image/png", "apple-touch-icon-152.png": "image/png",
		"apple-touch-icon-167.png": "image/png", "apple-touch-icon-180.png": "image/png",
	} {
		data, err := os.ReadFile(filepath.Join(root, name))
		if err != nil {
			return nil, err
		}
		assets["/"+name] = resource{kind, data}
	}
	return &api{s, assets}, nil
}

func respond(w http.ResponseWriter, status int, result any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(result)
}
func fail(w http.ResponseWriter, status int, message string) {
	respond(w, status, map[string]string{"error": message})
}

func (a *api) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	w.Header().Set("Referrer-Policy", "same-origin")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Cross-Origin-Resource-Policy", "same-origin")
	w.Header().Set("Content-Security-Policy", "default-src 'none'; connect-src 'self'; style-src 'self'; script-src 'self'; worker-src 'self'; manifest-src 'self'; img-src 'self' data:; frame-src 'self'; frame-ancestors 'self'; form-action 'none'; base-uri 'none'")
	uid := r.Header.Values("X-Trim-Userid")
	if len(uid) != 1 || uid[0] != a.s.owner {
		fail(w, 403, "请使用获准的飞牛账号登录。")
		return
	}
	path := r.URL.EscapedPath()
	if path == mount {
		path = "/"
	} else if strings.HasPrefix(path, mount+"/") {
		path = strings.TrimPrefix(path, mount)
	}
	if path == "/" {
		path = "/index.html"
	}
	if res, ok := a.resources[path]; ok {
		if r.Method != "GET" && r.Method != "HEAD" {
			fail(w, 405, "仅支持读取。")
			return
		}
		w.Header().Set("Content-Type", res.contentType)
		w.Header().Set("Content-Length", strconv.Itoa(len(res.data)))
		if r.Method == "GET" {
			w.Write(res.data)
		}
		return
	}
	client := "mobile"
	switch path {
	case "/api/sync":
		client = "macos"
	case "/api/access":
		if r.Header.Get("X-Meals-Client") == "macos" {
			client = "macos"
		}
	case "/api/revision", "/api/day":
	default:
		fail(w, 404, "页面不存在。")
		return
	}
	// No CORS, HTML form mutations or cross-site subresource requests.
	source := r.Header.Get("Sec-Fetch-Site")
	if len(r.Header.Values("X-Meals-Client")) != 1 || r.Header.Get("X-Meals-Client") != client ||
		(source != "" && source != "same-origin") || r.Header.Get("Origin") == "null" {
		fail(w, 403, "请从应用内操作。")
		return
	}
	change := r.Method == "POST"
	if (r.Method != "GET" && !change) || (change && (path == "/api/revision" || path == "/api/access")) {
		fail(w, 405, "不支持该操作。")
		return
	}
	// Only the gateway-approved owner reaches this read-only check. Do not
	// load the user's document while either client is verifying its session.
	if path == "/api/access" {
		respond(w, http.StatusOK, map[string]bool{"ready": true})
		return
	}
	snap := a.s.snapshot()
	today := a.s.now().In(time.FixedZone("UTC+8", 8*3600)).Format("2006-01-02")
	if !change && path == "/api/sync" {
		if snap.Revision > 0 && r.URL.Query().Get("revision") == strconv.FormatInt(snap.Revision, 10) {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		respond(w, 200, snap)
		return
	}
	if path == "/api/revision" {
		respond(w, 200, map[string]any{"today": today, "revision": snap.Revision, "updatedAt": snap.UpdatedAt})
		return
	}
	task := input{Mode: "view", Today: today, Day: r.URL.Query().Get("day"), Document: snap.Document}
	if task.Day == "" {
		task.Day = today
	}
	if change {
		media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
		if err != nil || media != "application/json" {
			fail(w, 415, "请求应为 JSON。")
			return
		}
		data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxRequest))
		if err != nil {
			fail(w, 413, "提交的内容过大或未完整传输。")
			return
		}
		var request struct {
			Revision *int64          `json:"revision"`
			Day      string          `json:"day"`
			Document json.RawMessage `json:"document"`
			Action   json.RawMessage `json:"action"`
		}
		decoder := json.NewDecoder(bytes.NewReader(data))
		decoder.DisallowUnknownFields()
		if decoder.Decode(&request) != nil || decoder.Decode(&struct{}{}) != io.EOF || request.Revision == nil {
			fail(w, 400, "提交的数据不完整。")
			return
		}
		if *request.Revision != snap.Revision {
			conflict(w)
			return
		}
		if path == "/api/sync" {
			if len(request.Document) > maxDoc {
				fail(w, 413, "同步资料超过 8 MB。")
				return
			}
			if !object(request.Document) || request.Action != nil || request.Day != "" {
				fail(w, 400, "未收到同步资料。")
				return
			}
			task.Mode = "validate"
			task.Document = request.Document
		} else {
			if snap.Revision == 0 {
				fail(w, 409, "请先在 Mac 上完成首次同步。")
				return
			}
			if !object(request.Action) || len(request.Action) > 64*1024 || len(request.Day) != 10 || request.Document != nil {
				fail(w, 400, "操作或日期无效。")
				return
			}
			task.Mode = "action"
			task.Day = request.Day
			task.Action = request.Action
		}
	}
	var result output
	if task.Document != nil {
		var err error
		result, err = a.s.calculate(r.Context(), task)
		if err != nil {
			fail(w, 503, "暂时无法生成计划，请稍后重试。")
			return
		}
		if result.Error != "" {
			fail(w, 422, result.Error)
			return
		}
	}
	if change {
		if r.Context().Err() != nil {
			return
		}
		var err error
		snap, err = a.s.commit(snap.Revision, result.Document)
		if errors.Is(err, stale) {
			conflict(w)
			return
		}
		if err != nil {
			fail(w, 503, "保存失败，原有资料未改动。")
			return
		}
		if path == "/api/sync" {
			respond(w, 200, snap)
			return
		}
	}
	respond(w, 200, map[string]any{"revision": snap.Revision, "updatedAt": snap.UpdatedAt, "today": today, "view": result.View})
}
func conflict(w http.ResponseWriter) {
	fail(w, 409, "另一台设备已修改计划，本次操作未保存。请刷新后重试。")
}
