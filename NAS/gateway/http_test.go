package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func engine(t *testing.T) string {
	t.Helper()
	f := os.Getenv("MEALS_TEST_ENGINE")
	if !filepath.IsAbs(f) {
		t.Fatal("Set MEALS_TEST_ENGINE to the local Swift planner binary")
	}
	return f
}
func fixture(t *testing.T) []byte {
	t.Helper()
	data, err := os.ReadFile("../engine/Tests/example.json")
	if err != nil {
		t.Fatal(err)
	}
	return data
}
func submit(s http.Handler, path, verb, client, uid string, payload any) *httptest.ResponseRecorder {
	data, _ := json.Marshal(payload)
	r := httptest.NewRequest(verb, mount+path, bytes.NewReader(data))
	if uid != "" {
		r.Header.Set("X-Trim-Userid", uid)
	}
	if client != "" {
		r.Header.Set("X-Meals-Client", client)
	}
	if verb == "POST" {
		r.Header.Set("Content-Type", "application/json")
	}
	w := httptest.NewRecorder()
	s.ServeHTTP(w, r)
	return w
}
func machine(t *testing.T) *store {
	t.Helper()
	s, err := makeStore(t.TempDir(), "4567", engine(t))
	if err != nil {
		t.Fatal(err)
	}
	s.now = func() time.Time { return time.Date(2026, 5, 11, 5, 0, 0, 0, time.UTC) }
	return s
}
func TestGate(t *testing.T) {
	a := &api{machine(t), map[string]resource{"/index.html": {"text/html", []byte("test")}}}
	for _, test := range []struct {
		path, verb, client, uid string
		status                  int
	}{
		{"/", "GET", "", "", 403}, {"/", "GET", "", "4568", 403}, {"/", "GET", "", "4567", 200},
		{"/api/day", "GET", "mobile", "", 403}, {"/api/sync", "GET", "macos", "4568", 403},
		{"/api/sync", "GET", "mobile", "4567", 403}, {"/api/sync", "GET", "", "4567", 403},
		{"/api/day", "GET", "mobile", "4567", 200}, {"/api/revision", "POST", "mobile", "4567", 405},
		{"/api/day", "POST", "mobile", "4567", 400}, {"/api/sync", "PUT", "macos", "4567", 405},
		{"/current.json", "GET", "", "4567", 404}, {"/../planner", "GET", "", "4567", 404},
		{"/api/sync", "OPTIONS", "macos", "4567", 405},
	} {
		w := submit(a, test.path, test.verb, test.client, test.uid, nil)
		if w.Code != test.status || !strings.Contains(w.Header().Get("Cache-Control"), "no-store") {
			t.Fatalf("%+v: got %v", test, w.Code)
		}
	}
	for _, kind := range []string{"duplicate", "cross-site", "form"} {
		r := httptest.NewRequest("POST", mount+"/api/sync", strings.NewReader("{}"))
		r.Header.Set("X-Trim-Userid", "4567")
		r.Header.Set("X-Meals-Client", "macos")
		r.Header.Set("Content-Type", "application/json")
		expected := 403
		switch kind {
		case "duplicate":
			r.Header.Add("X-Trim-Userid", "4567")
		case "cross-site":
			r.Header.Set("Sec-Fetch-Site", "cross-site")
		case "form":
			r.Header.Set("Content-Type", "text/plain")
			expected = 415
		}
		w := httptest.NewRecorder()
		a.ServeHTTP(w, r)
		if w.Code != expected {
			t.Fatal(kind, w.Code)
		}
	}
}
func TestSync(t *testing.T) {
	s := machine(t)
	a := &api{s, nil}
	mac := func(verb string, body any, code int) Snapshot {
		t.Helper()
		w := submit(a, "/api/sync", verb, "macos", "4567", body)
		if w.Code != code {
			t.Fatal("mac status", w.Code, code)
		}
		var snap Snapshot
		if code == 200 && json.Unmarshal(w.Body.Bytes(), &snap) != nil {
			t.Fatal("could not decode sync")
		}
		return snap
	}
	empty := mac("GET", nil, 200)
	if empty.Revision != 0 || string(empty.Document) != "null" {
		t.Fatal("uninitialized")
	}
	mac("POST", map[string]any{"revision": 0, "document": map[string]int{"schema": 1}}, 422)
	first := mac("POST", map[string]any{"revision": 0, "document": json.RawMessage(fixture(t))}, 200)
	if first.Revision <= 0 {
		t.Fatal("blank version")
	}
	w := submit(a, "/api/sync?revision="+fmt.Sprint(first.Revision), "GET", "macos", "4567", nil)
	if w.Code != 204 || w.Body.Len() != 0 {
		t.Fatal("revision poll")
	}
	w = submit(a, "/api/day", "GET", "mobile", "4567", nil)
	if w.Code != 200 || !strings.Contains(w.Body.String(), "全麦吐司") || strings.Contains(w.Body.String(), "\"deductions\"") {
		t.Fatal("mobile read")
	}
	confirm := func(rev int64, op string) *httptest.ResponseRecorder {
		return submit(a, "/api/day", "POST", "mobile", "4567", map[string]any{"day": "2026-05-11", "revision": rev, "action": map[string]any{"type": op, "slot": "first"}})
	}
	var wg sync.WaitGroup
	results := make(chan int, 2)
	for i := 0; i < 2; i++ {
		wg.Add(1)
		go func() { defer wg.Done(); results <- confirm(first.Revision, "confirm").Code }()
	}
	wg.Wait()
	codes := map[int]int{200: 0, 409: 0}
	for i := 0; i < 2; i++ {
		codes[<-results]++
	}
	if codes[200] != 1 || codes[409] != 1 {
		t.Fatal("concurrent", codes)
	}
	read := func(n int, grams int) Snapshot {
		t.Helper()
		current := mac("GET", nil, 200)
		var syncDoc struct {
			Pantry struct {
				Items   []struct{ Grams int }
				Records []json.RawMessage
			}
		}
		if json.Unmarshal(current.Document, &syncDoc) != nil || len(syncDoc.Pantry.Items) < 1 || syncDoc.Pantry.Items[0].Grams != grams || len(syncDoc.Pantry.Records) != n {
			t.Fatal("wrong quantities")
		}
		return current
	}
	second := read(1, 300)
	mac("POST", map[string]any{"revision": first.Revision, "document": first.Document}, 409)
	if confirm(second.Revision, "confirm").Code != 422 {
		t.Fatal("confirmed twice")
	}
	if confirm(second.Revision, "undo").Code != 200 {
		t.Fatal("undo")
	}
	third := read(0, 400)
	for _, file := range []string{"current.json", "previous.json"} {
		st, err := os.Stat(filepath.Join(s.dir, file))
		if err != nil || st.Mode().Perm() != 0600 {
			t.Fatal("wrong permissions")
		}
	}
	restored, err := makeStore(s.dir, "4567", engine(t))
	if err != nil || !bytes.Equal(restored.snapshot().Document, third.Document) || restored.snapshot().Revision != third.Revision {
		t.Fatal("failed restart", err)
	}
	if _, err = makeStore(s.dir, "4568", engine(t)); err == nil {
		t.Fatal("owner changed")
	}
	os.WriteFile(filepath.Join(s.dir, "current.json"), []byte("{"), 0600)
	if _, err = makeStore(s.dir, "4567", engine(t)); err == nil {
		t.Fatal("corrupt file ignored")
	}
}

func TestAccessCheck(t *testing.T) {
	// No store, snapshot or planner access should be needed.
	handler := &api{s: &store{owner: "4567"}}
	for _, test := range []struct {
		client, uid, verb string
		code              int
	}{
		{"macos", "4567", "GET", 200}, {"mobile", "4567", "GET", 200},
		{"mobile", "", "GET", 403}, {"macos", "1234", "GET", 403},
		{"", "4567", "GET", 403}, {"other", "4567", "GET", 403},
		{"mobile", "4567", "POST", 405}, {"macos", "4567", "POST", 405},
	} {
		res := submit(handler, "/api/access", test.verb, test.client, test.uid, nil)
		if res.Code != test.code || !strings.Contains(res.Header().Get("Cache-Control"), "no-store") {
			t.Fatalf("%+v: got %v", test, res.Code)
		}
		if test.code == 200 && strings.TrimSpace(res.Body.String()) != `{"ready":true}` {
			t.Fatal("Access check should not disclose data")
		}
	}
}
