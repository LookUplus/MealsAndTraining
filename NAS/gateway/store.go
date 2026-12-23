package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"sync"
	"time"
)

const maxDoc = 8 << 20
const maxRequest = 10 << 20
const blank = `{"schema":1,"pantry":{"items":[],"records":[]},"coffee":{"byDate":{}},"awayDays":[],"sickDays":[],"indoorDays":[],"temperatures":{},"ruofanByDate":{},"mealLocations":{},"forecasts":{}}`

var rejected = errors.New("invalid response")

type Snapshot struct {
	Revision  int64           `json:"revision"`
	UpdatedAt int64           `json:"updatedAt"`
	Document  json.RawMessage `json:"document"`
}
type record struct {
	Owner string `json:"owner"`
	Snapshot
}
type input struct {
	Mode     string          `json:"mode"`
	Today    string          `json:"today"`
	Day      string          `json:"day"`
	Document json.RawMessage `json:"document"`
	Action   json.RawMessage `json:"action,omitempty"`
}
type output struct {
	Error    string          `json:"error"`
	Document json.RawMessage `json:"document"`
	View     json.RawMessage `json:"view"`
}
type store struct {
	mu                  sync.RWMutex
	current             Snapshot
	dir, owner, planner string
	jobs                chan struct{}
	now                 func() time.Time
}

func object(v []byte) bool {
	return len(v) > 1 && v[0] == '{' && json.Valid(v)
}

// The child sees one snapshot on stdin and no account IDs or request headers.
func (s *store) calculate(ctx context.Context, task input) (output, error) {
	var result output
	ctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	select {
	case s.jobs <- struct{}{}:
		defer func() { <-s.jobs }()
	case <-ctx.Done():
		return result, ctx.Err()
	}
	in, err := json.Marshal(task)
	if err != nil {
		return result, err
	}
	cmd := exec.CommandContext(ctx, s.planner)
	cmd.Env = []string{"TZ=Asia/Shanghai", "LANG=C.UTF-8", "SWIFT_BACKTRACE=enable=no"}
	cmd.Stdin = bytes.NewReader(in)
	cmd.Stderr = io.Discard
	data, err := cmd.Output()
	if err != nil {
		return result, err
	}
	if len(data) > maxRequest || json.Unmarshal(data, &result) != nil {
		return result, rejected
	}
	if result.Error != "" {
		return result, nil
	}
	if task.Mode != "view" && (!object(result.Document) || len(result.Document) > maxDoc) {
		return result, rejected
	}
	if task.Mode != "validate" && (!object(result.View) || len(result.View) > maxRequest-1024) {
		return result, rejected
	}
	return result, nil
}

func makeStore(dir, owner, planner string) (*store, error) {
	s := &store{dir: dir, owner: owner, planner: planner, now: time.Now, jobs: make(chan struct{}, 2)}
	if err := os.MkdirAll(dir, 0700); err != nil {
		return nil, err
	}
	if err := os.Chmod(dir, 0700); err != nil {
		return nil, err
	}
	// Verify the target binary, Foundation and the planner before accepting a single request.
	check, err := s.calculate(context.Background(), input{"view", "2026-01-12", "2026-01-12", json.RawMessage(blank), nil})
	if err != nil || check.Error != "" || !object(check.View) {
		return nil, rejected
	}
	data, err := os.ReadFile(filepath.Join(dir, "current.json"))
	if os.IsNotExist(err) {
		if _, e := os.Stat(filepath.Join(dir, "previous.json")); !os.IsNotExist(e) {
			return nil, rejected
		}
		return s, nil
	}
	var r record
	if err != nil || len(data) > maxRequest || json.Unmarshal(data, &r) != nil || r.Owner != owner ||
		r.Revision <= 0 || r.Revision > 9007199254740990 || !object(r.Document) {
		return nil, rejected
	}
	check, err = s.calculate(context.Background(), input{Mode: "validate", Document: r.Document})
	if err != nil || check.Error != "" {
		return nil, rejected
	}
	s.current = r.Snapshot
	return s, nil
}
func (s *store) snapshot() Snapshot {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.current
}

var stale = errors.New("stale revision")

// Fully persist a new snapshot before making it visible. One previous revision is
// retained inside the owner's private app directory, not under the web root.
func (s *store) commit(base int64, doc json.RawMessage) (Snapshot, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.current.Revision != base {
		return Snapshot{}, stale
	}
	if len(doc) > maxDoc || !object(doc) {
		return Snapshot{}, rejected
	}
	now := s.now().UnixMilli()
	rev := base + 1
	if base == 0 {
		rev = now
	}
	next := Snapshot{rev, now, doc}
	data, err := json.Marshal(record{s.owner, next})
	if err != nil {
		return Snapshot{}, err
	}
	temp, err := os.CreateTemp(s.dir, ".new-*")
	if err != nil {
		return Snapshot{}, err
	}
	defer os.Remove(temp.Name())
	if _, err = temp.Write(data); err == nil {
		err = temp.Sync()
	}
	closeErr := temp.Close()
	if err != nil {
		return Snapshot{}, err
	}
	if closeErr != nil {
		return Snapshot{}, closeErr
	}
	live := filepath.Join(s.dir, "current.json")
	if base != 0 {
		prev := filepath.Join(s.dir, ".last")
		if err = os.Remove(prev); err != nil && !os.IsNotExist(err) {
			return Snapshot{}, err
		}
		if err = os.Link(live, prev); err != nil {
			return Snapshot{}, err
		}
		if err = os.Rename(prev, filepath.Join(s.dir, "previous.json")); err != nil {
			return Snapshot{}, err
		}
	}
	if err = os.Rename(temp.Name(), live); err != nil {
		return Snapshot{}, err
	}
	s.current = next
	if directory, e := os.Open(s.dir); e == nil {
		_ = directory.Sync()
		_ = directory.Close()
	}
	return next, nil
}
