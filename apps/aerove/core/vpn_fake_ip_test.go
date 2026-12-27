package core

import (
	"encoding/json"
	"errors"
	"net/netip"
	"os"
	"path/filepath"
	"testing"

	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
)

func TestAndroidVPNFakeIPChecksOnlyActiveCustomSubnets(t *testing.T) {
	dns := &config.DNS{
		Enable: true, IPv6: true, EnhancedMode: constant.DNSFakeIP,
		FakeIPRange:  netip.MustParsePrefix("198.19.0.1/16"),
		FakeIPRange6: netip.MustParsePrefix("fd11::1/64"),
	}
	cfg := &config.Config{DNS: dns}
	for _, address := range []string{"198.19.0.1/30", "fd11::1/126"} {
		if err := validateAndroidVPNFakeIP(address, cfg); !errors.Is(err, errVPNFakeIPOverlap) {
			t.Errorf("%s: want a collision, got %v", address, err)
		}
	}
	for _, address := range []string{"", "198.18.0.1/30,fdfe:dcba:9876::1/126", "198.20.0.1/30,fd12::1/126"} {
		if err := validateAndroidVPNFakeIP(address, cfg); err != nil {
			t.Errorf("%s: unexpected collision: %v", address, err)
		}
	}
	dns.FakeIPRange = netip.MustParsePrefix("198.18.0.1/16")
	dns.FakeIPRange6 = netip.MustParsePrefix("fdfe:dcba:9876::1/64")
	if err := validateAndroidVPNFakeIP("198.18.0.1/30,fdfe:dcba:9876:0:0:0:0:1/126", cfg); err != nil {
		t.Fatalf("stock ranges must keep working in their original pools: %v", err)
	}
	dns.IPv6 = false
	if err := validateAndroidVPNFakeIP("fdfe:dcba:9876::5/126", cfg); err != nil {
		t.Fatalf("inactive IPv6 pool: %v", err)
	}
	dns.Enable = false
	if err := validateAndroidVPNFakeIP("198.18.0.5/30", cfg); err != nil {
		t.Fatalf("disabled DNS: %v", err)
	}
}

func TestAndroidVPNFakeIPRejectsProfileSwitchAndKeepsTheAppliedConfig(t *testing.T) {
	home := t.TempDir()
	previousHome := constant.Path.HomeDir()
	constant.SetHomeDir(home)
	t.Cleanup(func() { constant.SetHomeDir(previousHome) })
	const safe = "dns: {enable: true, enhanced-mode: fake-ip, fake-ip-range: 198.18.0.1/16, nameserver: [1.1.1.1]}\n"
	const conflicting = "dns: {enable: true, enhanced-mode: fake-ip, fake-ip-range: 198.19.0.1/16, nameserver: [1.1.1.1]}\n"
	path := filepath.Join(home, "config.yaml")
	if err := os.WriteFile(path, []byte(safe), 0o600); err != nil {
		t.Fatal(err)
	}
	active, err := loadConfig(path)
	if err != nil {
		t.Fatal(err)
	}
	previousConfig, previousTunAddresses := currentConfig, androidTunAddresses
	currentConfig, androidTunAddresses = active, "198.19.0.1/30"
	t.Cleanup(func() { currentConfig, androidTunAddresses = previousConfig, previousTunAddresses })
	const record = `{"yaml-md5":"safe"}`
	withAppliedSetup(t, json.RawMessage(record))
	params := paramsWithRecord(`{"yaml-md5":"conflict"}`)
	params.Base = &SetupBase{Path: writeBaseProfile(t, "rules: ['MATCH,DIRECT']\n"), Overlay: conflicting}
	if err := applyConfig(params); !errors.Is(err, errVPNFakeIPOverlap) {
		t.Fatalf("recipe apply should reject the conflicting DNS pool, got %v", err)
	}
	if onDisk, err := os.ReadFile(path); err != nil || string(onDisk) != safe {
		t.Fatalf("rejected recipe replaced the stored profile: %s %v", onDisk, err)
	}
	if err := os.WriteFile(path, []byte(conflicting), 0o600); err != nil {
		t.Fatal(err)
	}
	params.Base = nil
	if err := applyConfig(params); !errors.Is(err, errVPNFakeIPOverlap) {
		t.Fatalf("materialized apply should reject the conflicting DNS pool, got %v", err)
	}
	if currentConfig != active || string(appliedSetup) != record || androidTunAddresses != "198.19.0.1/30" {
		t.Fatal("rejected apply lost the prior running state or receipt")
	}
}
