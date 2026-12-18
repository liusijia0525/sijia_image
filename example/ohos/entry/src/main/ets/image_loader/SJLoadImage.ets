import { image as ImageKit } from '@kit.ImageKit'
import { common } from '@kit.AbilityKit'
import { http } from '@kit.NetworkKit'
import { FlutterInjector } from '@ohos/flutter_ohos'
import { ImageKnife, ImageKnifeOption } from '@ohos/imageknife'
import {
  SJImageRequest,
  SJImageResponse,
  SJLoadImageCallback,
  SJLoadImageDelegate,
  SJMultiFrameImage,
  SJSingleFrameImage,
} from 'sijia_image/src/main/ets/components/plugin/loader/SJImageLoader'
import { Log, SJStringUtils } from 'sijia_base_kit/src/main/ets/components/utils/SJUniqueKey'
import { localImageFilePath } from './LocalImageFile'

const TAG: string = 'SJImage'
const TAG1: string = 'SJLoadImage'
const NETWORK_TIMEOUT_MS: number = 5000
const IMAGEKNIFE_CACHE_MAX_ENTRIES: number = 512
const IMAGEKNIFE_CACHE_MAX_BYTES: number = 512 * 1024 * 1024
const MAX_IMAGE_DIMENSION: number = 4096
const MAX_DECODED_PIXELS: number = 64 * 1024 * 1024
const MAX_DECODED_FRAMES: number = 1024

export class SJLoadImage implements SJLoadImageDelegate {
  private appContext: common.Context
  private readonly abilityContext: common.UIAbilityContext | null = null
  private imageKnifeInitPromise: Promise<void> | null = null

  constructor(appContext: common.Context, abilityContext?: common.UIAbilityContext) {
    this.appContext = appContext
    this.abilityContext = abilityContext ?? null
  }

  private ensureImageKnifeInit(): Promise<void> {
    if (this.imageKnifeInitPromise !== null) {
      return this.imageKnifeInitPromise
    }
    this.imageKnifeInitPromise = ImageKnife.getInstance()
      .initFileCache(this.abilityContext ?? this.appContext,
        IMAGEKNIFE_CACHE_MAX_ENTRIES, IMAGEKNIFE_CACHE_MAX_BYTES)
      .then((): void => {
      })
      .catch((error: Error) => {
        this.imageKnifeInitPromise = null
        throw error
      })
    return this.imageKnifeInitPromise
  }

  private async withTimeout<T>(operation: Promise<T>, message: string): Promise<T> {
    let timerId: number = -1
    const timeout = new Promise<T>((_resolve, reject) => {
      timerId = setTimeout(() => {
        reject(new Error(message))
      }, NETWORK_TIMEOUT_MS)
    })
    try {
      return await Promise.race([operation, timeout])
    } finally {
      clearTimeout(timerId)
    }
  }

  // 解码和清理都完成后再交付结果，调用方抛错也不触发第二次回调。
  load(imageRequest: SJImageRequest, callback: SJLoadImageCallback): void {
    this.completeLoad(imageRequest, callback)
  }

  private async completeLoad(imageRequest: SJImageRequest, callback: SJLoadImageCallback): Promise<void> {
    let response = new SJImageResponse(imageRequest)
    try {
      response = await this.loadResponse(imageRequest)
    } catch (error) {
      response.error = `${TAG}:: ${String(error)}`
    }
    try {
      callback(response)
    } catch (error) {
      Log.e('load() callback failed', String(error), TAG, TAG1)
    }
  }

  private async loadResponse(imageRequest: SJImageRequest): Promise<SJImageResponse> {
    if (SJStringUtils.isEmpty(imageRequest.url)) {
      throw new Error('imageRequest.url is empty')
    }
    if (!Number.isFinite(imageRequest.width) || imageRequest.width < 0 ||
      !Number.isFinite(imageRequest.height) || imageRequest.height < 0 ||
      !Number.isFinite(imageRequest.scale) || imageRequest.scale <= 0) {
      throw new Error('Invalid requested image dimensions or scale')
    }
    Log.d('load()', `requestId=${imageRequest.requestId}, url=${imageRequest.url}`, TAG, TAG1)
    if (imageRequest.url.startsWith('http://') || imageRequest.url.startsWith('https://')) {
      return this.loadNetworkImage(imageRequest)
    } else if (imageRequest.url.startsWith('file://')) {
      const path = localImageFilePath(imageRequest.url)
      return this.decodeImageSource(ImageKit.createImageSource(path), imageRequest)
    } else if (imageRequest.url.startsWith('asset://')) {
      return this.loadNativeAssetImage(imageRequest)
    }
    return this.loadFlutterAssetImage(imageRequest)
  }

  // ImageKnife 下载或解码失败后，再尝试一次直接下载。
  private async loadNetworkImage(imageRequest: SJImageRequest): Promise<SJImageResponse> {
    try {
      await this.withTimeout(this.ensureImageKnifeInit(), 'ImageKnife init timed out')
      const option: ImageKnifeOption = {
        loadSrc: imageRequest.url,
        context: this.abilityContext ?? undefined,
      }
      const cachePath = await this.withTimeout(
        ImageKnife.getInstance().preLoadCache(option),
        'ImageKnife preload timed out',
      )
      if (SJStringUtils.isEmpty(cachePath)) {
        throw new Error('ImageKnife cache path is empty')
      }
      return await this.decodeImageSource(ImageKit.createImageSource(cachePath), imageRequest)
    } catch (error) {
      Log.e('ImageKnife failed, fallback http', String(error), TAG, TAG1)
    }
    return this.loadNetworkImageWithHttp(imageRequest)
  }

  private async loadNetworkImageWithHttp(imageRequest: SJImageRequest): Promise<SJImageResponse> {
    const request = http.createHttp()
    try {
      const response = await request.request(imageRequest.url, {
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: NETWORK_TIMEOUT_MS,
        readTimeout: NETWORK_TIMEOUT_MS,
      })
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new Error(`HTTP status ${response.responseCode}`)
      }
      if (!(response.result instanceof ArrayBuffer)) {
        throw new Error('HTTP response is not binary image data')
      }
      return await this.decodeImageSource(ImageKit.createImageSource(response.result), imageRequest)
    } finally {
      try {
        request.destroy()
      } catch (error) {
        Log.e('HttpRequest.destroy()', String(error), TAG, TAG1)
      }
    }
  }

  private async loadNativeAssetImage(imageRequest: SJImageRequest): Promise<SJImageResponse> {
    let name = imageRequest.url.split('/').pop() ?? ''
    name = name.split('.').shift() ?? ''
    if (SJStringUtils.isEmpty(name)) {
      throw new Error('native asset name is empty')
    }
    const data = await this.appContext.resourceManager.getMediaByName(name)
    const buffer = data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength)
    return this.decodeImageSource(ImageKit.createImageSource(buffer), imageRequest)
  }

  private async loadFlutterAssetImage(imageRequest: SJImageRequest): Promise<SJImageResponse> {
    const flutterLoader = FlutterInjector.getInstance().getFlutterLoader()
    const path = SJStringUtils.isNotEmpty(imageRequest.flutterPackageName)
      ? flutterLoader.getLookupKeyForAsset(imageRequest.url, imageRequest.flutterPackageName)
      : flutterLoader.getLookupKeyForAsset(imageRequest.url)
    if (SJStringUtils.isEmpty(path)) {
      throw new Error('Flutter asset path is empty')
    }
    // 使用资源字节而非共享 rawfile fd，避免不同请求关闭同一路径的描述符。
    const data = await this.appContext.resourceManager.getRawFileContent(path)
    const buffer = data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength)
    return this.decodeImageSource(ImageKit.createImageSource(buffer), imageRequest)
  }

  private async decodeImageSource(imageSource: ImageKit.ImageSource | undefined | null,
    imageRequest: SJImageRequest): Promise<SJImageResponse> {
    if (imageSource === undefined || imageSource === null) {
      throw new Error('imageSource is null')
    }
    try {
      let frameCount = 0
      try {
        frameCount = await imageSource.getFrameCount()
      } catch (error) {
        Log.d('getFrameCount() failed, fallback mimeType', String(error), TAG, TAG1)
      }
      const info = imageSource.getImageInfoSync()
      const isMultiFrame = frameCount > 1 ||
        (frameCount === 0 && info.mimeType !== undefined && info.mimeType.toLowerCase() === 'image/gif')
      return isMultiFrame
        ? await this.decodeMultiFrame(imageSource, imageRequest, info, frameCount)
        : await this.decodeSingleFrame(imageSource, imageRequest, info)
    } finally {
      try {
        await imageSource.release()
      } catch (error) {
        Log.e('ImageSource.release()', String(error), TAG, TAG1)
      }
    }
  }

  private async decodeMultiFrame(imageSource: ImageKit.ImageSource,
    imageRequest: SJImageRequest, info: ImageKit.ImageInfo, frameCount: number): Promise<SJImageResponse> {
    const delayTimeList = await imageSource.getDelayTimeList()
    const expectedFrames = frameCount > 0 ? frameCount : delayTimeList.length
    const options = this.decodeOptions(info, imageRequest, expectedFrames)
    const list = await imageSource.createPixelMapList(options)
    try {
      if (list.length !== expectedFrames) {
        throw new Error('Decoded frame count does not match the image metadata')
      }
      this.validateDecodedImages(list, imageRequest)
      const response = new SJImageResponse(imageRequest)
      response.multiFrameImage = new SJMultiFrameImage(list, delayTimeList)
      return response
    } catch (error) {
      for (const bitmap of list) {
        await this.releasePixelMap(bitmap)
      }
      throw new Error(String(error))
    }
  }

  private async decodeSingleFrame(imageSource: ImageKit.ImageSource,
    imageRequest: SJImageRequest, info: ImageKit.ImageInfo): Promise<SJImageResponse> {
    const bitmap = await imageSource.createPixelMap(this.decodeOptions(info, imageRequest, 1))
    try {
      this.validateDecodedImages([bitmap], imageRequest)
      const response = new SJImageResponse(imageRequest)
      response.singleFrameImage = new SJSingleFrameImage(bitmap)
      return response
    } catch (error) {
      await this.releasePixelMap(bitmap)
      throw new Error(String(error))
    }
  }

  private decodeOptions(info: ImageKit.ImageInfo, request: SJImageRequest,
    frameCount: number): ImageKit.DecodingOptions {
    if (!Number.isSafeInteger(frameCount) || frameCount < 1 || frameCount > MAX_DECODED_FRAMES) {
      throw new Error(`Image exceeds the ${MAX_DECODED_FRAMES}-frame decode budget`)
    }
    const width = info.size.width
    const height = info.size.height
    if (!Number.isSafeInteger(width) || width < 1 || !Number.isSafeInteger(height) || height < 1) {
      throw new Error('Image metadata has invalid dimensions')
    }
    // Dart 已经将逻辑尺寸乘过 DPR，width/height 是设备像素，不能再乘 scale。
    const maxWidth = this.requestedLimit(request.width)
    const maxHeight = this.requestedLimit(request.height)
    const ratio = Math.min(1, maxWidth / width, maxHeight / height,
      Math.sqrt(MAX_DECODED_PIXELS / frameCount / width / height))
    return {
      desiredSize: {
        width: Math.max(1, Math.floor(width * ratio)),
        height: Math.max(1, Math.floor(height * ratio)),
      },
      desiredPixelFormat: ImageKit.PixelMapFormat.RGBA_8888,
    }
  }

  private validateDecodedImages(list: Array<ImageKit.PixelMap>, request: SJImageRequest): void {
    let totalPixels = 0
    for (const bitmap of list) {
      const size = bitmap.getImageInfoSync().size
      if (!Number.isSafeInteger(size.width) || size.width < 1 ||
        !Number.isSafeInteger(size.height) || size.height < 1 ||
        size.width > this.requestedLimit(request.width) || size.height > this.requestedLimit(request.height)) {
        throw new Error('Decoded image exceeds the requested dimensions')
      }
      totalPixels += size.width * size.height
      if (totalPixels > MAX_DECODED_PIXELS) {
        throw new Error('Decoded images exceed the total pixel budget')
      }
    }
  }

  private requestedLimit(size: number): number {
    return size > 0 ? Math.max(1, Math.min(MAX_IMAGE_DIMENSION, Math.floor(size))) : MAX_IMAGE_DIMENSION
  }

  private async releasePixelMap(bitmap: ImageKit.PixelMap): Promise<void> {
    try {
      await bitmap.release()
    } catch (error) {
      Log.e('PixelMap.release()', String(error), TAG, TAG1)
    }
  }
}
