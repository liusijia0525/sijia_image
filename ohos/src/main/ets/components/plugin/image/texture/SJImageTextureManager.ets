import { SJImageRequest } from '../../loader/SJImageRequest'
import { SJImageTexture } from './SJImageTexture'

export { SJImageTexture } from './SJImageTexture'

export class SJImageTextureManager {
  private static readonly cache: Map<SJImageRequest, SJImageTexture> = new Map()

  public static put(imageRequest: SJImageRequest, imageTexture: SJImageTexture): void {
    if (imageRequest === null || imageRequest === undefined) {
      return
    }
    if (imageTexture === null || imageTexture === undefined) {
      return
    }
    if (SJImageTextureManager.get(imageRequest) === imageTexture) {
      return
    }

    SJImageTextureManager.remove(imageRequest)
    SJImageTextureManager.cache.set(imageRequest, imageTexture)
  }

  public static get(request: SJImageRequest): SJImageTexture | null {
    if (request === null || request === undefined) {
      return null
    }

    let SJImageTexture: SJImageTexture | null = null
    SJImageTextureManager.cache.forEach((value, key) => {
      if (request.uniqueKey() === key.uniqueKey()) {
        SJImageTexture = value
      }
    })
    return SJImageTexture
  }

  public static remove(request: SJImageRequest): void {
    if (request === null || request === undefined) {
      return
    }

    const keys = SJImageTextureManager.cache.keys()
    for (const key of keys) {
      if (key.uniqueKey() === request.uniqueKey()) {
        const texture = SJImageTextureManager.cache.get(key)
        // 先移出缓存，清理过程不再暴露已释放的纹理。
        SJImageTextureManager.cache.delete(key)
        texture?.release()
        break
      }
    }
  }

  public static clear(pluginId: string): void {
    if (pluginId === null || pluginId === undefined) {
      return
    }

    const keys = SJImageTextureManager.cache.keys()
    for (const key of keys) {
      if (key.pluginId === pluginId) {
        const texture = SJImageTextureManager.cache.get(key)
        SJImageTextureManager.cache.delete(key)
        texture?.release()
      }
    }
  }
}
