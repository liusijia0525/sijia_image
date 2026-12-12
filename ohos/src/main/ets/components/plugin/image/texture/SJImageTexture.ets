import { image as ImageKit } from '@kit.ImageKit'
import { SJBaseImage } from '../SJBaseImage'
import { SJMultiFrameImage, SJOnFrameAvailableListener } from '../SJMultiFrameImage'
import { SJSingleFrameImage } from '../SJSingleFrameImage'
import { SJAppBackgroundStateListener, SJImageLifecycleState, SJImage } from '../../SJImage'
import { TextureRegistry } from '@ohos/flutter_ohos'
import { Log } from 'sijia_base_kit/src/main/ets/components/utils/SJUniqueKey'
import NativeImage from 'libsijia_image.so'

const TAG: string = 'SJImage'
const TAG1: string = 'SJImageTexture'

/**
 * 通过 Flutter TextureRegistry 管理纹理及图片的所有权。
 *
 * 每帧通过 NativeWindow 缓冲队列提交，消费端归还缓冲后才允许复用。
 * setTextureBackGroundPixelMap 会在平台线程直接释放旧缓冲，不能用于连续更新。
 */
export class SJImageTexture implements SJOnFrameAvailableListener, SJAppBackgroundStateListener {
  private img: SJBaseImage
  private textureRegistry: TextureRegistry | null = null
  private textureRegistered: boolean = false
  private released: boolean = false
  private textureId: number = -1
  private textureWidth: number = 0
  private textureHeight: number = 0
  private frameUpdating: boolean = false
  private surfaceProducer: number = 0
  private readonly lifecycle: SJImageLifecycleState

  constructor(
    img: SJBaseImage,
    textureRegistry: TextureRegistry,
    _scale: number,
    _viewWidth: number,
    _viewHeight: number,
    lifecycle: SJImageLifecycleState = SJImage.defaultLifecycle,
  ) {
    this.img = img
    this.textureRegistry = textureRegistry
    this.lifecycle = lifecycle
    try {
      let bitmap: ImageKit.PixelMap | null = null
      if (img instanceof SJMultiFrameImage) {
        bitmap = img.firstFrame
      } else if (img instanceof SJSingleFrameImage) {
        bitmap = img.bitmap
      }
      if (bitmap === null) {
        throw new Error('image bitmap is null')
      }
      const bitmapInfo = bitmap.getImageInfoSync()

      // createSurfaceTexture 会创建额外的 ImageReceiver；这里只需分配 ID 并注册。
      this.textureId = textureRegistry.getTextureId()
      this.textureWidth = bitmapInfo.size.width
      this.textureHeight = bitmapInfo.size.height

      // registerTexture 可能在 native 注册成功后抛错，也必须尝试注销该 ID。
      this.textureRegistered = true
      const entry = textureRegistry.registerTexture(this.textureId)
      textureRegistry.setTextureBufferSize(this.textureId, this.textureWidth, this.textureHeight)
      this.surfaceProducer =
        NativeImage.createSurfaceProducer(entry.getSurfaceId(), this.textureWidth, this.textureHeight)
      if (!NativeImage.drawSurfaceProducer(this.surfaceProducer, bitmap)) {
        throw new Error('Unable to submit the first texture frame')
      }
      if (img instanceof SJMultiFrameImage && img.getFrameCount() > 1) {
        img.bindLifecycle(this.lifecycle)
        img.onFrameAvailableListener = this
        this.lifecycle.addBackgroundListener(this)
        img.start()
      }
    } catch (e) {
      this.release()
      throw new Error(String(e))
    }
  }

  public release(): void {
    if (this.released) {
      return
    }
    this.released = true
    this.lifecycle.removeBackgroundListener(this)
    if (this.img instanceof SJMultiFrameImage) {
      this.img.pause()
      this.img.onFrameAvailableListener = null
    }

    const textureRegistry = this.textureRegistry
    this.textureRegistry = null
    if (this.textureRegistered && textureRegistry !== null) {
      this.textureRegistered = false
      try {
        // 先等 raster 结束当前帧，再拆生产者窗口。
        textureRegistry.unregisterTexture(this.textureId)
      } catch (e) {
        Log.e('unregisterTexture()', `textureId=${this.textureId}, error=${String(e)}`, TAG, TAG1)
      }
    }
    const surfaceProducer = this.surfaceProducer
    this.surfaceProducer = 0
    if (surfaceProducer !== 0) {
      try {
        NativeImage.releaseSurfaceProducer(surfaceProducer)
      } catch (e) {
        Log.e('releaseSurfaceProducer()', `textureId=${this.textureId}, error=${String(e)}`, TAG, TAG1)
      }
    }
    this.img.dispose()
  }

  onFrameAvailable(bitmap: ImageKit.PixelMap): void {
    if (this.released || this.frameUpdating || this.lifecycle.isAppInBackground || this.surfaceProducer === 0 ||
      bitmap === null) {
      return
    }
    this.frameUpdating = true
    try {
      NativeImage.drawSurfaceProducer(this.surfaceProducer, bitmap)
    } catch (e) {
      Log.e('drawSurfaceProducer()', `textureId=${this.textureId}, error=${String(e)}`, TAG, TAG1)
    } finally {
      this.frameUpdating = false
    }
  }

  onAppBackgroundStateChanged(isInBackground: boolean): void {
    if (this.released || !(this.img instanceof SJMultiFrameImage)) {
      return
    }
    if (isInBackground) {
      this.img.pause()
    } else {
      this.img.start()
    }
  }

  public getTextureId(): number {
    return this.textureId
  }

  public getTextureWidth(): number {
    return this.textureWidth
  }

  public getTextureHeight(): number {
    return this.textureHeight
  }

  toMap(): Map<Object, Object> {
    const map: Map<Object, Object> = new Map()
    map.set('textureId', this.textureId)
    map.set('textureWidth', this.textureWidth)
    map.set('textureHeight', this.textureHeight)
    map.set('isMultiFrameImage', (this.img instanceof SJMultiFrameImage))
    return map
  }
}

export interface SJDrawCompletionCallback {
  onDrawCompletion(ok: boolean): void
}
