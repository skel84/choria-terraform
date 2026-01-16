package main

import (
	"bytes"
	"crypto/ed25519"
	"crypto/tls"
	"encoding/hex"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"
)

type loginResponse struct {
	Token string `json:"token"`
	Error string `json:"error"`
}

func main() {
	var seedFile string
	var tokenFile string
	var user string
	var pass string
	var url string
	var insecure bool

	flag.StringVar(&seedFile, "seed", "", "Path to ed25519 seed file (hex) used for signing")
	flag.StringVar(&tokenFile, "token", "", "Path to write the JWT token")
	flag.StringVar(&user, "user", "", "Username")
	flag.StringVar(&pass, "pass", "", "Password")
	flag.StringVar(&url, "url", "", "Login URL")
	flag.BoolVar(&insecure, "insecure", false, "Skip TLS verification")
	flag.Parse()

	if seedFile == "" || tokenFile == "" || user == "" || pass == "" || url == "" {
		fmt.Fprintln(os.Stderr, "missing required flags")
		os.Exit(2)
	}

	seedHex, err := os.ReadFile(seedFile)
	if err != nil {
		fmt.Fprintf(os.Stderr, "read seed: %v\n", err)
		os.Exit(1)
	}
	seed, err := hex.DecodeString(strings.TrimSpace(string(seedHex)))
	if err != nil {
		fmt.Fprintf(os.Stderr, "decode seed: %v\n", err)
		os.Exit(1)
	}
	if len(seed) != ed25519.SeedSize {
		fmt.Fprintf(os.Stderr, "invalid seed length: %d\n", len(seed))
		os.Exit(1)
	}

	priv := ed25519.NewKeyFromSeed(seed)
	pub := priv.Public().(ed25519.PublicKey)

	timestamp := strconv.FormatInt(time.Now().Unix(), 10)
	sig := ed25519.Sign(priv, []byte(fmt.Sprintf("%s:%s:%s", timestamp, user, pass)))

	payload := map[string]string{
		"username":   user,
		"password":   pass,
		"signature":  hex.EncodeToString(sig),
		"public_key": hex.EncodeToString(pub),
		"timestamp":  timestamp,
	}

	body, err := json.Marshal(payload)
	if err != nil {
		fmt.Fprintf(os.Stderr, "marshal: %v\n", err)
		os.Exit(1)
	}

	client := &http.Client{}
	if strings.HasPrefix(url, "https://") {
		client.Transport = &http.Transport{TLSClientConfig: &tls.Config{InsecureSkipVerify: insecure}}
	}

	resp, err := client.Post(url, "application/json", bytes.NewReader(body))
	if err != nil {
		fmt.Fprintf(os.Stderr, "post: %v\n", err)
		os.Exit(1)
	}
	defer resp.Body.Close()

	respBody, err := io.ReadAll(resp.Body)
	if err != nil {
		fmt.Fprintf(os.Stderr, "read response: %v\n", err)
		os.Exit(1)
	}
	if resp.StatusCode != http.StatusOK {
		fmt.Fprintf(os.Stderr, "login failed: %s\n", strings.TrimSpace(string(respBody)))
		os.Exit(1)
	}

	var lr loginResponse
	if err := json.Unmarshal(respBody, &lr); err != nil {
		fmt.Fprintf(os.Stderr, "decode response: %v\n", err)
		os.Exit(1)
	}
	if lr.Error != "" {
		fmt.Fprintf(os.Stderr, "login error: %s\n", lr.Error)
		os.Exit(1)
	}
	if lr.Token == "" {
		fmt.Fprintln(os.Stderr, "login error: empty token")
		os.Exit(1)
	}

	if err := os.WriteFile(tokenFile, []byte(lr.Token), 0600); err != nil {
		fmt.Fprintf(os.Stderr, "write token: %v\n", err)
		os.Exit(1)
	}

	fmt.Printf("Token saved to %s\n", tokenFile)
}
