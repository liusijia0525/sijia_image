import { fileIo } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'
import { FlutterInjector } from '@ohos/flutter_ohos'
import { ImageKnife } from '@ohos/imageknife'
import {
  SJGetImageLocalPathCallback,
  SJGetImageLocalPathDelegate,
  SJImageRequest,
} from 'sijia_image/src/main/ets/components/plugin/loader/SJImageLoader'
import { Log, SJStringUtils } from 'sijia_base_kit/src/main/ets/components/utils/SJUniqueKey'
import { localImageFilePath } from './LocalImageFile'

const TAG: string = 'SJImage'
const TAG1: string = 'SJGetImageLocalPath'
const IMAGEKNIFE_CACHE_MAX_ENTRIES: number = 512
const IMAGEKNIFE_CACHE_MAX_BYTES: number = 512 * 1024 * 1024
const NETWORK_TIMEOUT_MS: number = 5000

export class SJGetImageLocalPath implements SJGetImageLocalPathDelegate {
  private appContext: common.Context
  private readonly abilityContext: common.UIAbilityContext | null = null
  private imageKnifeInitPromise: Promise<void> | null = null

  constructor(appContext: common.Context, abilityContext?: common.UIAbilityContext) {
    this.appContext = appContext
    this.abilityContext = abilityContext ?? null
  }

  getImageLocalPath(imageRequest: SJImageRequest, callback: SJGetImageLocalPathCallback): void {
    Log.d('getImageLocalPath()', `requestId=${imageRequest.requestId}, url=${imageRequest.url}`, TAG, TAG1)
    this.completePath(imageRequest, callback)
  }

  private async completePath(imageRequest: SJImageRequest, callback: SJGetImageLocalPathCallback): Promise<void> {
    let path = ''
    let errorMessage = ''
    try {
      path = await this.resolvePath(imageRequest)
      Log.d('getImageLocalPath() result', `requestId=${imageRequest.requestId}, path=${path}`, TAG, TAG1)
    } catch (error) {
      errorMessage = `SJGetImageLocalPath:: ${String(error)}`
      Log.e('getImageLocalPath()', `requestId=${imageRequest.requestId}, error=${String(error)}`, TAG, TAG1)
    }
    try {
      callback(errorMessage, path)
    } catch (error) {
      Log.e('getImageLocalPath() callback failed', String(error), TAG, TAG1)
    }
  }

  private async resolvePath(imageRequest: SJImageRequest): Promise<string> {
    const url = imageRequest.url
    if (SJStringUtils.isEmpty(url)) {
      throw new Error('imageRequest.url is empty')
    }
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return this.networkPath(url)
    }
    if (url.startsWith('file://')) {
      return this.localFilePath(url)
    }
    if (url.startsWith('asset://')) {
      return ''
    }
    return this.flutterAssetPath(imageRequest)
  }

  private async networkPath(url: string): Promise<string> {
    try {
      await this.withTimeout(this.ensureImageKnifeInit())
    } catch (error) {
      Log.e('ImageKnife init failed', String(error), TAG, TAG1)
      return ''
    }
    if (!ImageKnife.getInstance().isFileCacheInit()) {
      return ''
    }
    const fileKey = ImageKnife.getInstance().getEngineKeyImpl().generateFileKey(url)
    let cachePath = ''
    try {
      cachePath = ImageKnife.getInstance().getFileCache().getFileToPath(fileKey)
    } catch (error) {
      Log.e('ImageKnife getFileToPath()', String(error), TAG, TAG1)
      return ''
    }
    if (SJStringUtils.isEmpty(cachePath) || !this.fileExists(cachePath)) {
      return ''
    }
    return cachePath
  }

  private localFilePath(url: string): string {
    const path = localImageFilePath(url)
    if (!this.fileExists(path)) {
      return ''
    }
    return path
  }

  private flutterAssetPath(imageRequest: SJImageRequest): string {
    const flutterLoader = FlutterInjector.getInstance().getFlutterLoader()
    const key = SJStringUtils.isNotEmpty(imageRequest.flutterPackageName)
      ? flutterLoader.getLookupKeyForAsset(imageRequest.url, imageRequest.flutterPackageName)
      : flutterLoader.getLookupKeyForAsset(imageRequest.url)
    const dataDir = flutterLoader.initResult?.dataDirPath ?? ''
    if (SJStringUtils.isEmpty(key) || SJStringUtils.isEmpty(dataDir)) {
      return ''
    }
    const path = `${dataDir}/${key}`
    if (!this.fileExists(path)) {
      return ''
    }
    return path
  }

  private ensureImageKnifeInit(): Promise<void> {
    if (this.imageKnifeInitPromise !== null) {
      return this.imageKnifeInitPromise
    }
    if (ImageKnife.getInstance().isFileCacheInit()) {
      this.imageKnifeInitPromise = Promise.resolve()
      return this.imageKnifeInitPromise
    }
    this.imageKnifeInitPromise = ImageKnife.getInstance()
      .initFileCache(this.abilityContext ?? this.appContext, IMAGEKNIFE_CACHE_MAX_ENTRIES, IMAGEKNIFE_CACHE_MAX_BYTES)
      .then((): void => {
      })
      .catch((error: Error) => {
        this.imageKnifeInitPromise = null
        throw error
      })
    return this.imageKnifeInitPromise
  }

  private async withTimeout(operation: Promise<void>): Promise<void> {
    let timerId: number = -1
    const timeout = new Promise<void>((_resolve, reject) => {
      timerId = setTimeout(() => reject(new Error('ImageKnife init timed out')), NETWORK_TIMEOUT_MS)
    })
    try {
      await Promise.race([operation, timeout])
    } finally {
      clearTimeout(timerId)
    }
  }

  private fileExists(path: string): boolean {
    try {
      return fileIo.accessSync(path)
    } catch (_error) {
      return false
    }
  }
}
