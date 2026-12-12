import { FlutterEngine, MethodCall, MethodResult } from '@ohos/flutter_ohos'
import { image } from '@kit.ImageKit'
import { SJMethodParser } from 'sijia_base_kit/src/main/ets/components/utils/SJUniqueKey'
import { SJImageLoader, SJLoadImageDelegate, SJLoadImageCallback, SJImageRequest, SJImageResponse,
  SJSingleFrameImage, SJMultiFrameImage } from 'sijia_image/src/main/ets/components/plugin/loader/SJImageLoader'
import { SJImageBytesManager } from 'sijia_image/src/main/ets/components/plugin/image/bytes/SJImageBytesManager'
import { SJImageTextureManager } from 'sijia_image/src/main/ets/components/plugin/image/texture/SJImageTextureManager'
import { DeepTestProbe } from './DeepTestHost'

// Only values and weak references are retained. No manager/private state is patched.
class ObservedRequest {
  request: SJImageRequest
  completed: boolean = false
  error: string = ''
  width: number = 0
  height: number = 0
  single: WeakRef<SJSingleFrameImage> | null = null
  multi: WeakRef<SJMultiFrameImage> | null = null
  pixels: Array<WeakRef<image.PixelMap>> = []

  constructor(request: SJImageRequest) {
    this.request = new SJImageRequest(request.pluginId, request.requestId, request.url,
      request.width, request.height, request.scale, request.flutterPackageName)
  }

  complete(response: SJImageResponse): void {
    this.completed = true
    this.error = response.error
    if (response.singleFrameImage) {
      const img = response.singleFrameImage
      this.single = new WeakRef(img)
      this.width = img.getWidth()
      this.height = img.getHeight()
      if (img.bitmap) this.pixels.push(new WeakRef(img.bitmap))
    }
    if (response.multiFrameImage) {
      const img = response.multiFrameImage
      this.multi = new WeakRef(img)
      this.width = img.firstFrameInfo.size.width
      this.height = img.firstFrameInfo.size.height
      for (const pixel of img.list) this.pixels.push(new WeakRef(pixel))
    }
  }
}

class ObservedLoader implements SJLoadImageDelegate {
  private delegate: SJLoadImageDelegate
  constructor(delegate: SJLoadImageDelegate) { this.delegate = delegate }
  load(request: SJImageRequest, callback: SJLoadImageCallback): void {
    const record = new ObservedRequest(request)
    PackageProbe.observations.push(record)
    this.delegate.load(request, (response: SJImageResponse): void => {
      record.complete(response)
      callback(response)
    })
  }
}

export class PackageProbe implements DeepTestProbe {
  static observations: Array<ObservedRequest> = []
  private static childReports: Array<Map<string, Object>> = []

  constructor() { this.ensureObserver() }

  private ensureObserver(): void {
    const delegate = SJImageLoader.loadImageDelegate
    if (delegate && !(delegate instanceof ObservedLoader)) {
      SJImageLoader.loadImageDelegate = new ObservedLoader(delegate)
    }
  }

  private numberMetadata(value: number): Object {
    // Preserve the real SJImageRequest above; only JSON-facing observation values
    // need a printable representation for deliberately invalid numeric inputs.
    return Number.isFinite(value) ? value : String(value)
  }

  snapshot(): Map<string, Object> {
    this.ensureObserver()
    const records: Array<Map<string, Object>> = []
    let bytesCount: number = 0
    let textureCount: number = 0
    let imageAlive: number = 0
    let pixelAlive: number = 0
    let complete: number = 0
    const byteKeys: Set<string> = new Set()
    const textureKeys: Set<string> = new Set()
    for (const item of PackageProbe.observations) {
      const single = item.single?.deref()
      const multi = item.multi?.deref()
      const bytes = SJImageBytesManager.get(item.request)
      const texture = SJImageTextureManager.get(item.request)
      if (bytes && !byteKeys.has(item.request.uniqueKey())) {
        byteKeys.add(item.request.uniqueKey())
        bytesCount++
      }
      if (texture && !textureKeys.has(item.request.uniqueKey())) {
        textureKeys.add(item.request.uniqueKey())
        textureCount++
      }
      if (single || multi) imageAlive++
      if (item.completed) complete++
      let pixels: number = 0
      for (const pixel of item.pixels) if (pixel.deref()) pixels++
      pixelAlive += pixels
      records.push(new Map<string, Object>([
        ['requestId', item.request.requestId], ['pluginId', item.request.pluginId], ['url', item.request.url],
        ['requestedWidth', this.numberMetadata(item.request.width)],
        ['requestedHeight', this.numberMetadata(item.request.height)], ['scale', this.numberMetadata(item.request.scale)],
        ['completed', item.completed], ['error', item.error], ['width', item.width], ['height', item.height],
        ['bytesManaged', bytes !== null], ['textureManaged', texture !== null],
        ['imageAlive', single !== undefined || multi !== undefined], ['pixelMapAliveCount', pixels],
        ['singleBitmapPresent', single?.bitmap !== null && single?.bitmap !== undefined],
        ['frameCount', item.pixels.length], ['currentIndex', multi?.getCurrentIndex() ?? -1],
        ['textureId', texture?.getTextureId() ?? -1],
      ]))
    }
    return new Map<string, Object>([
      ['observerInstalled', SJImageLoader.loadImageDelegate instanceof ObservedLoader],
      ['observedRequests', records.length], ['loadStarted', records.length], ['loadCompleted', complete],
      ['knownBytesCount', bytesCount], ['knownTextureCount', textureCount],
      ['imageAliveCount', imageAlive], ['pixelMapAliveCount', pixelAlive], ['records', records],
      ['childReports', PackageProbe.childReports],
    ])
  }

  onMethodCall(call: MethodCall, result: MethodResult, _engine: FlutterEngine): boolean {
    if (call.method === 'probe.childReady') {
      PackageProbe.childReports.push(new Map<string, Object>([
        ['engineId', SJMethodParser.getString(call, 'engineId') ?? ''],
        ['denied', SJMethodParser.getBoolean(call, 'denied') ?? false],
        ['nativePointer', String(_engine.getFlutterNapi().nativeShellHolderId)],
      ]))
      result.success(null)
      return true
    }
    if (call.method !== 'probe.pixels') return false
    const id = SJMethodParser.getString(call, 'requestId') ?? ''
    const frame = SJMethodParser.getInt(call, 'frame') ?? -1
    this.readPixels(id, frame, result)
    return true
  }

  private async readPixels(id: string, frame: number, result: MethodResult): Promise<void> {
    try {
      const item = PackageProbe.observations.slice().reverse()
        .find((entry: ObservedRequest): boolean => entry.request.requestId === id)
      if (!item) throw new Error('No real load observed for requestId ' + id)
      const multi = item.multi?.deref()
      const index = frame >= 0 ? frame : (multi?.getCurrentIndex() ?? 0)
      const pixel = item.pixels[index]?.deref()
      if (!pixel) throw new Error('PixelMap is no longer available')
      const info = pixel.getImageInfoSync()
      const rowBytes = pixel.getBytesNumberPerRow()
      const buffer = new ArrayBuffer(pixel.getPixelBytesNumber())
      await pixel.readPixelsToBuffer(buffer)
      const bytes = new Uint8Array(buffer)
      let hash: number = 2166136261
      for (let y = 0; y < info.size.height; y++) {
        for (let x = 0; x < info.size.width * 4; x++) {
          hash = Math.imul(hash ^ bytes[y * rowBytes + x], 16777619) >>> 0
        }
      }
      const offset = Math.floor(info.size.height / 2) * rowBytes + Math.floor(info.size.width / 2) * 4
      const center: Array<number> = [bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3]]
      result.success(new Map<string, Object>([
        ['requestId', id], ['width', info.size.width], ['height', info.size.height], ['rowBytes', rowBytes],
        ['frameIndex', index], ['frameCount', item.pixels.length], ['centerRgba', center], ['rgbaHash', hash],
      ]))
    } catch (error) {
      result.error('image_test_pixels_unavailable', String(error), null)
    }
  }
}
