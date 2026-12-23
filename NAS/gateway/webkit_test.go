package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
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
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		r.Header.Set("X-Trim-Userid", "4567")
		t.Log(r.Method, r.URL.Path, r.Header.Get("X-Meals-Client"), r.Header.Get("Sec-Fetch-Site"), r.Header.Get("Origin"))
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
}
