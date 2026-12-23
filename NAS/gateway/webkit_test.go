package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"sync/atomic"
	"testing"
	"time"
)

// The synthetic gateway is only compiled by go test and binds a random loopback port.
func TestWebKit(t *testing.T) {
	client := os.Getenv("MEALS_WEBKIT_TEST")
	if client == "" {
		t.Skip("Run Integration/check.sh for a complete native Mac and browser test")
	}
	s := machine(t)
	a, e := routes(s, "../meals/app/www")
	if e != nil {
		t.Fatal(e)
	}
	var roots, renewals, probes, mobileChecks atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		r.Header.Set("X-Trim-Userid", "4567")
		t.Log(r.Method, r.URL.Path, r.Header.Get("X-Meals-Client"), r.Header.Get("Sec-Fetch-Site"), r.Header.Get("Origin"))
		// The real homepage and the bridge share one WebKit data store. Only the
		// homepage's async script can restore this synthetic, HTTP-only cookie.
		session, _ := r.Cookie("testSession")
		expired := session != nil && session.Value == "expired"
		w.Header().Set("Cache-Control", "no-store")
		if r.Method == http.MethodGet && r.URL.Path == "/fixture/expire-mobile" {
			http.SetCookie(w, &http.Cookie{Name: "testSession", Value: "expired", Path: "/", HttpOnly: true})
			w.WriteHeader(http.StatusNoContent)
			return
		}
		if r.Method == http.MethodGet && r.URL.Path == "/" && expired {
			roots.Add(1)
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Write([]byte(`<!doctype html><script>fetch('/fixture/refresh')</script>`))
			return
		}
		if r.Method == http.MethodGet && r.URL.Path == "/fixture/refresh" && expired {
			renewals.Add(1)
			http.SetCookie(w, &http.Cookie{Name: "testSession", Value: "ready", Path: "/", HttpOnly: true})
			w.WriteHeader(http.StatusNoContent)
			return
		}
		if expired {
			w.Header().Set("Content-Type", "text/plain")
			w.Write([]byte("invalid token"))
			return
		}
		if r.Method == http.MethodGet && r.Header.Get("X-Meals-Client") == "macos" {
			if r.URL.Path == mount+"/api/sync" && r.URL.Query().Get("revision") != "" && session == nil {
				http.SetCookie(w, &http.Cookie{Name: "testSession", Value: "expired", Path: "/", HttpOnly: true})
			}
			if r.URL.Path == mount+"/api/access" && session != nil && session.Value == "ready" {
				probes.Add(1)
			}
		}
		if r.Method == http.MethodGet && r.URL.Path == mount+"/api/access" && r.Header.Get("X-Meals-Client") == "mobile" && session != nil && session.Value == "ready" {
			mobileChecks.Add(1)
		}
		a.ServeHTTP(w, r)
	}))
	defer srv.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 55*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, client, srv.URL, "../engine/Tests/example.json", os.Getenv("MEALS_TEST_OUTPUT"))
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if e = cmd.Run(); e != nil {
		t.Fatal(e)
	}
	if roots.Load() != 2 || renewals.Load() != 2 || probes.Load() < 1 || mobileChecks.Load() != 1 {
		t.Fatalf("unexpected recovery requests: homepage=%d renewals=%d access=%d", roots.Load(), renewals.Load(), probes.Load())
	}
}
