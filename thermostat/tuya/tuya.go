// Package tuya is a minimal client for the Tuya Cloud OpenAPI (v1.0),
// enough to read a device's status and send it commands.
package tuya

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Endpoints per data center.
var Endpoints = map[string]string{
	"eu": "https://openapi.tuyaeu.com",
	"us": "https://openapi.tuyaus.com",
	"cn": "https://openapi.tuyacn.com",
	"in": "https://openapi.tuyain.com",
}

type Client struct {
	BaseURL      string
	ClientID     string
	ClientSecret string
	HTTP         *http.Client

	mu      sync.Mutex
	token   string
	expires time.Time
}

func New(region, clientID, secret string) (*Client, error) {
	base, ok := Endpoints[region]
	if !ok {
		return nil, fmt.Errorf("unknown region %q", region)
	}
	return &Client{
		BaseURL:      base,
		ClientID:     clientID,
		ClientSecret: secret,
		HTTP:         &http.Client{Timeout: 15 * time.Second},
	}, nil
}

type envelope struct {
	Success bool            `json:"success"`
	Code    int             `json:"code"`
	Msg     string          `json:"msg"`
	Result  json.RawMessage `json:"result"`
}

// sign builds the HMAC-SHA256 signature Tuya expects:
// clientID + accessToken + t + METHOD\n sha256(body)\n \n path?sortedQuery
func (c *Client) sign(method, pathQuery string, body []byte, token, t string) string {
	sum := sha256.Sum256(body)
	stringToSign := method + "\n" + hex.EncodeToString(sum[:]) + "\n\n" + pathQuery
	mac := hmac.New(sha256.New, []byte(c.ClientSecret))
	mac.Write([]byte(c.ClientID + token + t + stringToSign))
	return strings.ToUpper(hex.EncodeToString(mac.Sum(nil)))
}

func sortQuery(pathQuery string) string {
	path, q, ok := strings.Cut(pathQuery, "?")
	if !ok || q == "" {
		return path
	}
	parts := strings.Split(q, "&")
	sort.Strings(parts)
	return path + "?" + strings.Join(parts, "&")
}

func (c *Client) do(method, pathQuery string, body any, withToken bool, out any) error {
	var raw []byte
	if body != nil {
		var err error
		if raw, err = json.Marshal(body); err != nil {
			return err
		}
	}
	token := ""
	if withToken {
		var err error
		if token, err = c.accessToken(); err != nil {
			return err
		}
	}
	pathQuery = sortQuery(pathQuery)
	t := strconv.FormatInt(time.Now().UnixMilli(), 10)

	req, err := http.NewRequest(method, c.BaseURL+pathQuery, bytes.NewReader(raw))
	if err != nil {
		return err
	}
	req.Header.Set("client_id", c.ClientID)
	req.Header.Set("t", t)
	req.Header.Set("sign_method", "HMAC-SHA256")
	req.Header.Set("sign", c.sign(method, pathQuery, raw, token, t))
	if token != "" {
		req.Header.Set("access_token", token)
	}
	if raw != nil {
		req.Header.Set("Content-Type", "application/json")
	}

	resp, err := c.HTTP.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		return err
	}
	var env envelope
	if err := json.Unmarshal(data, &env); err != nil {
		return fmt.Errorf("tuya: HTTP %d: %s", resp.StatusCode, data)
	}
	if !env.Success {
		if env.Code == 1010 || env.Code == 1011 { // token invalid / expired
			c.mu.Lock()
			c.token = ""
			c.mu.Unlock()
		}
		return fmt.Errorf("tuya: %s (code %d)", env.Msg, env.Code)
	}
	if out != nil {
		return json.Unmarshal(env.Result, out)
	}
	return nil
}

func (c *Client) accessToken() (string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.token != "" && time.Now().Before(c.expires) {
		return c.token, nil
	}
	var r struct {
		AccessToken string `json:"access_token"`
		ExpireTime  int    `json:"expire_time"`
	}
	c.mu.Unlock()
	err := c.do("GET", "/v1.0/token?grant_type=1", nil, false, &r)
	c.mu.Lock()
	if err != nil {
		return "", err
	}
	c.token = r.AccessToken
	c.expires = time.Now().Add(time.Duration(r.ExpireTime)*time.Second - time.Minute)
	return c.token, nil
}

// Status returns the device's data points by code, e.g. "temp_current" -> 200.
func (c *Client) Status(deviceID string) (map[string]any, error) {
	var items []struct {
		Code  string `json:"code"`
		Value any    `json:"value"`
	}
	if err := c.do("GET", "/v1.0/devices/"+deviceID+"/status", nil, true, &items); err != nil {
		return nil, err
	}
	m := make(map[string]any, len(items))
	for _, it := range items {
		m[it.Code] = it.Value
	}
	return m, nil
}

type Command struct {
	Code  string `json:"code"`
	Value any    `json:"value"`
}

// Send issues commands to the device.
func (c *Client) Send(deviceID string, cmds ...Command) error {
	body := map[string]any{"commands": cmds}
	var ok bool
	if err := c.do("POST", "/v1.0/devices/"+deviceID+"/commands", body, true, &ok); err != nil {
		return err
	}
	if !ok {
		return fmt.Errorf("tuya: device rejected command")
	}
	return nil
}
