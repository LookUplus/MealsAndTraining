package main

import (
	"fmt"
	"image/color"
	"image/png"
	"net/http"
	"strings"
	"testing"
)

func TestAppleTouchIcons(t *testing.T) {
	site, err := routes(&store{owner: "4567"}, "../meals/app/www")
	if err != nil {
		t.Fatal(err)
	}
	html := submit(site, "/", http.MethodGet, "", "4567", nil).Body.String()
	if strings.Count(html, "rel=\"apple-touch-icon\"") != 4 {
		t.Fatal("Expected an explicit Apple touch icon for each supported size")
	}
	for _, n := range []int{120, 152, 167, 180} {
		url := fmt.Sprintf("/apple-touch-icon-%d.png", n)
		tag := fmt.Sprintf("rel=\"apple-touch-icon\" sizes=\"%dx%d\" href=\"%s\"", n, n, mount+url)
		if !strings.Contains(html, tag) {
			t.Fatalf("Missing %s", url)
		}
		if submit(site, url, http.MethodGet, "", "", nil).Code != 403 {
			t.Fatal("Expected the same access check as the app")
		}
		res := submit(site, url, http.MethodGet, "", "4567", nil)
		if res.Code != 200 || res.Header().Get("Content-Type") != "image/png" {
			t.Fatalf("Unavailable %s", url)
		}
		img, err := png.Decode(res.Body)
		if err != nil || img.Bounds().Dx() != n || img.Bounds().Dy() != n {
			t.Fatalf("Incorrect PNG size for %s", url)
		}
		// The OS supplies the outer mask. The artwork should have uninterrupted
		// opaque background from left to right, including all four corners.
		top, bottom := [3]int{88, 89, 103}, [3]int{45, 49, 66}
		for y := 0; y < n; y++ {
			for x := 0; x < n; x++ {
				_, _, _, a := img.At(x, y).RGBA()
				if a != 0xffff {
					t.Fatalf("Unexpected transparency in %s", url)
				}
				// Allow two levels for gradient dithering and resampling. All four
				// edges should match the intended background, with no outer stroke.
				if x > 0 && x < n-1 && y > 0 && y < n-1 {
					continue
				}
				got := color.RGBAModel.Convert(img.At(x, y)).(color.RGBA)
				for i, c := range []uint8{got.R, got.G, got.B} {
					want := top[i] + (bottom[i]-top[i])*y/(n-1)
					if diff := int(c) - want; diff < -2 || diff > 2 {
						t.Fatalf("Edge artifact at (%d,%d) in %s", x, y, url)
					}
				}
			}
		}
	}
}
