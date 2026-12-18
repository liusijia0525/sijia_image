import { image } from '@kit.ImageKit'
import { SJBaseImage } from './SJBaseImage'
import { SJImageLifecycleState, SJImage } from '../SJImage'

export class SJMultiFrameImage extends SJBaseImage {
  public readonly list: Array<image.PixelMap>
  public readonly delayTimeList: Array<number>
  public readonly firstFrame: image.PixelMap
  public readonly firstFrameInfo: image.ImageInfo
  public onFrameAvailableListener: SJOnFrameAvailableListener | null = null
  private released: boolean = false
  private currentIndex: number = 0
  private timerId: number | null = null
  private timerGeneration: number = 0
  private lifecycle: SJImageLifecycleState = SJImage.defaultLifecycle

  constructor(list: Array<image.PixelMap>, delayTimeList: Array<number>) {
    super()
    this.list = list
    this.delayTimeList = delayTimeList
    this.firstFrame = list[0]
    this.firstFrameInfo = this.firstFrame.getImageInfoSync()
  }

  public dispose(): void {
    this.release()
  }

  public async release(): Promise<void> {
    if (this.released) {
      return
    }
    // 先占住释放，避免 stop() 和 dispose() 同时进来把同一批 PixelMap 释放两次。
    // 已经排队的下一帧也会在 await 让出后看到 released。
    this.released = true
    this.pause()
    this.onFrameAvailableListener = null

    for (const bitmap of this.list) {
      try {
        await bitmap.release()
      } catch (_e) {
      }
    }
  }

  // 首帧已由 SJImageTexture 提交。currentIndex 是当前已显示帧，先等这一帧的时长再提交下一帧。
  start(): void {
    if (this.released || this.lifecycle.isAppInBackground || this.timerId !== null ||
      this.onFrameAvailableListener === null) {
      return
    }
    const n = this.list.length
    if (n <= 1) {
      return
    }

    const waitMs = this.delayTimeList[this.currentIndex] ?? 0
    const generation = this.timerGeneration
    this.timerId = setTimeout(() => {
      if (generation !== this.timerGeneration) {
        return
      }
      this.timerId = null
      if (this.released || this.lifecycle.isAppInBackground) {
        return
      }
      const nextIndex = (this.currentIndex + 1) % n
      const bitmap = this.list[nextIndex]
      // 监听器可能同步调用 start；必须先更新当前帧，再安排其显示时长。
      this.currentIndex = nextIndex
      try {
        if (bitmap !== null) {
          this.onFrameAvailableListener?.onFrameAvailable(bitmap)
        }
      } finally {
        if (generation === this.timerGeneration) {
          this.start()
        }
      }
    }, waitMs)
  }

  /** Switch ownership before playback; no timer from the previous state may survive. */
  bindLifecycle(lifecycle: SJImageLifecycleState): void {
    this.pause()
    this.lifecycle = lifecycle
  }

  /** 暂停并使已入队的旧回调失效，前台 start 后继续当前帧。 */
  pause(): void {
    this.timerGeneration++
    if (this.timerId !== null) {
      clearTimeout(this.timerId)
      this.timerId = null
    }
  }

  stop(): void {
    this.release()
  }

  getCurrentFrame(): image.PixelMap | null {
    return this.list[this.getCurrentIndex()]
  }

  getCurrentIndex(): number {
    return this.currentIndex
  }

  getFrameCount(): number {
    return this.list.length
  }
}

export interface SJOnFrameAvailableListener {
  onFrameAvailable(bitmap: image.PixelMap): void
}
