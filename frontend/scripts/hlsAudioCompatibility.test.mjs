import test from "node:test";
import assert from "node:assert/strict";
import { compatibleMaster } from "../src/lib/hlsAudioCompatibility.js";

const stereo = '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="AAC Stereo",DEFAULT=YES,URI="aac/index.m3u8?token=a,b"';
const surround = '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="E-AC-3 Surround",DEFAULT=NO,URI="surround/index.m3u8"';
const subtitles = '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="English",URI="en/index.m3u8"';
const hd = '#EXT-X-STREAM-INF:BANDWIDTH=12563064,RESOLUTION=1440x1080,CODECS="avc1.640028,mp4a.40.2,ec-3",AUDIO="audio",SUBTITLES="subs"';
const video = 'video/index.m3u8?Policy=abc&Signature=xyz';
const master = ['#EXTM3U', stereo, surround, subtitles, hd, video, ''].join('\r\n');
const aacOnly = { isTypeSupported: type => type === 'audio/mp4; codecs="mp4a.40.2"' };

test("remove unsupported Dolby from the rendition list and codec declarations only", () => {
  const expected = master.replace(surround + '\r\n', '').replace(',ec-3', '');
  assert.equal(compatibleMaster(master, aacOnly), expected);
  assert.equal(compatibleMaster(expected, aacOnly), expected);
  const ac3 = master.replace('E-AC-3','AC-3').replace('ec-3','ac-3');
  assert.equal(compatibleMaster(ac3, aacOnly), expected);
});

test("keep supported Dolby, native-only environments and manifests without an AAC fallback unchanged", () => {
  assert.equal(compatibleMaster(master, { isTypeSupported: () => true }), master);
  assert.equal(compatibleMaster(master, undefined), master);
  for (const source of [master.replace(stereo, ''), master.replace('AAC Stereo', 'AAC Surround'),
    master.replace('DEFAULT=YES','DEFAULT=NO'), '#EXTM3U\n#EXTINF:6,\na.m4s']) {
    assert.equal(compatibleMaster(source, aacOnly), source);
  }
});

test("apply fallback across shared quality variants without changing independent groups", () => {
  const other = hd.replace('AUDIO="audio"', 'AUDIO="other"');
  const multi = master + hd + '\nsecond.m3u8\n' + other + '\nthird.m3u8';
  const result = compatibleMaster(multi, aacOnly);
  assert.equal(result.split(',ec-3').length - 1, 1);
  assert.ok(result.endsWith(other + '\nthird.m3u8'));
  assert.equal(result.split('avc1.640028').length - 1, 3);
});
