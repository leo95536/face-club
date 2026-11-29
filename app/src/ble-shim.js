// 앱(Capacitor) 안에서만: face_monitor.html이 쓰는 Web Bluetooth 일부를 네이티브 BLE 플러그인으로 흉내 냄.
// 웹(Bluefy·GitHub Pages)에서는 아무것도 하지 않음 → 같은 face_monitor.html이 두 곳에서 그대로 돎.
// 쓰는 기능: requestDevice, gatt.connect/disconnect, getPrimaryService, getCharacteristic,
//            startNotifications + characteristicvaluechanged, readValue, writeValue(WithResponse), gattserverdisconnected
import { Capacitor } from '@capacitor/core';
import { BleClient } from '@capacitor-community/bluetooth-le';

const lc = (u) => String(u).toLowerCase();
const toDV = (b) => (b instanceof DataView ? b : ArrayBuffer.isView(b) ? new DataView(b.buffer, b.byteOffset, b.byteLength) : new DataView(b));
function notFound(what) { const e = new Error('NotFoundError: ' + what); e.name = 'NotFoundError'; return e; }

class ShimCharacteristic extends EventTarget {
  constructor(device, service, uuid) { super(); this._dev = device; this._svc = service; this.uuid = uuid; this.value = null; }
  async readValue() { this.value = await BleClient.read(this._dev.id, this._svc, this.uuid); return this.value; }
  async startNotifications() {
    await BleClient.startNotifications(this._dev.id, this._svc, this.uuid, (v) => {
      this.value = v;
      this.dispatchEvent(new Event('characteristicvaluechanged'));   // e.target = 이 특성, e.target.value = DataView
    });
    return this;
  }
  async stopNotifications() { await BleClient.stopNotifications(this._dev.id, this._svc, this.uuid); return this; }
  async writeValueWithResponse(buf) { await BleClient.write(this._dev.id, this._svc, this.uuid, toDV(buf)); }
  async writeValueWithoutResponse(buf) { await BleClient.writeWithoutResponse(this._dev.id, this._svc, this.uuid, toDV(buf)); }
  async writeValue(buf) { return this.writeValueWithResponse(buf); }
}

class ShimService {
  constructor(device, svc) { this.device = device; this.uuid = svc.uuid; this._chars = svc.characteristics.map((c) => lc(c.uuid)); }
  async getCharacteristic(uuid) {
    const u = lc(uuid);
    if (this._chars.indexOf(u) < 0) throw notFound(u);   // 예: FaceBLE01에는 헤드 특성이 없음 → 페이지가 잡아서 예전 방식으로
    return new ShimCharacteristic(this.device, this.uuid, u);
  }
}

class ShimDevice extends EventTarget {
  constructor(id, name) {
    super();
    this.id = id; this.name = name || 'FaceClub';
    const dev = this;
    this._services = [];
    this.gatt = {
      device: dev,
      connected: false,
      async connect() {
        await BleClient.connect(dev.id, () => dev._lost());
        this.connected = true;
        dev._services = await BleClient.getServices(dev.id);
        return this;
      },
      disconnect() { BleClient.disconnect(dev.id).catch(() => {}); dev._lost(); },
      async getPrimaryService(uuid) {
        const s = dev._services.find((x) => lc(x.uuid) === lc(uuid));
        if (!s) throw notFound(uuid);
        return new ShimService(dev, s);
      },
    };
  }
  _lost() {   // 끊김 이벤트는 한 번만
    if (!this.gatt.connected) return;
    this.gatt.connected = false;
    this.dispatchEvent(new Event('gattserverdisconnected'));
  }
}

let ready = null;
const bluetooth = {
  async getAvailability() { return true; },
  async requestDevice(opts) {
    ready = ready || BleClient.initialize();
    await ready;
    const services = [];
    ((opts && opts.filters) || []).forEach((f) => (f.services || []).forEach((s) => services.push(lc(s))));
    const d = await BleClient.requestDevice({
      services: services.length ? services : undefined,
      optionalServices: ((opts && opts.optionalServices) || []).map(lc),
    });
    return new ShimDevice(d.deviceId, d.name);
  },
};

if (Capacitor.isNativePlatform()) {
  Object.defineProperty(navigator, 'bluetooth', { value: bluetooth, configurable: true });
  window.FACECLUB_APP = true;
  document.addEventListener('DOMContentLoaded', () => {
    const i = document.getElementById('info');
    if (i && /Bluefy|Web Bluetooth/.test(i.textContent)) i.textContent = '연결 버튼을 누르세요';
  });
}
