/*
* Copyright (c) 2023 Hunan OpenValley Digital Industry Development Co., Ltd.
* Licensed under the Apache License, Version 2.0 (the "License");
* you may not use this file except in compliance with the License.
* You may obtain a copy of the License at
*
*     http://www.apache.org/licenses/LICENSE-2.0
*
* Unless required by applicable law or agreed to in writing, software
* distributed under the License is distributed on an "AS IS" BASIS,
* WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
* See the License for the specific language governing permissions and
* limitations under the License.
*/

import { image } from "@kit.ImageKit";

export interface BitmapPixels {
  pointer: number;
  length: number;
  width: number;
  height: number;
  rowBytes: number;
  flutterPixelFormat: number;
}

// 返回一份独立、紧密排列的拷贝。Dart 读完后释放指针。
export const napiGetBitmapPixelsPtr: (bitmap: image.PixelMap) => BitmapPixels;
export const napiReleaseBitmapPixelsPtr: (pixelPtr: number) => void;

// 持有 Flutter surface 队列上独立的生产者端。注销纹理前先释放。
export const createSurfaceProducer: (surfaceId: number, width: number, height: number) => number;
// 队列已满、release fence 未就绪，或句柄已释放时返回 false。
export const drawSurfaceProducer: (producer: number, bitmap: image.PixelMap) => boolean;
export const releaseSurfaceProducer: (producer: number) => void;
