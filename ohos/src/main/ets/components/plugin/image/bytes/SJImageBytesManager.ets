import { SJImageRequest } from '../../loader/SJImageRequest'
import { SJImageBytes } from './SJImageBytes'

export { SJImageBytes } from './SJImageBytes'

export class SJImageBytesManager {
  private static readonly cache: Map<SJImageRequest, SJImageBytes> = new Map()

  public static put(imageRequest: SJImageRequest, imageBytes: SJImageBytes): void {
    if (imageRequest === null || imageRequest === undefined) {
      return
    }
    if (imageBytes === null || imageBytes === undefined) {
      return
    }

    SJImageBytesManager.remove(imageRequest)
    SJImageBytesManager.cache.set(imageRequest, imageBytes)
  }

  public static get(request: SJImageRequest): SJImageBytes | null {
    if (request === null || request === undefined) {
      return null
    }

    let imageBytes: SJImageBytes | null = null
    SJImageBytesManager.cache.forEach((value, key) => {
      if (request.uniqueKey() === key.uniqueKey()) {
        imageBytes = value
      }
    })
    return imageBytes
  }

  public static remove(request: SJImageRequest): void {
    if (request === null || request === undefined) {
      return
    }

    const keys = SJImageBytesManager.cache.keys()
    for (const key of keys) {
      if (key.uniqueKey() === request.uniqueKey()) {
        const bytes = SJImageBytesManager.cache.get(key)
        SJImageBytesManager.cache.delete(key)
        bytes?.release()
        break
      }
    }
  }

  public static clear(pluginId: string): void {
    if (pluginId === null || pluginId === undefined) {
      return
    }

    const keys = SJImageBytesManager.cache.keys()
    for (const key of keys) {
      if (key.pluginId === pluginId) {
        const bytes = SJImageBytesManager.cache.get(key)
        SJImageBytesManager.cache.delete(key)
        bytes?.release()
      }
    }
  }
}
