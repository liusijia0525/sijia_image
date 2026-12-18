/*
* Copyright (c) 2023 Hunan OpenValley Digital Industry Development Co., Ltd.
* Licensed under the Apache License, Version 2.0 (the "License").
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

import Want from '@ohos.app.ability.Want'
import AbilityConstant from '@ohos.app.ability.AbilityConstant'
import common from '@ohos.app.ability.common'
import window from '@ohos.window'
import { FlutterAbility, FlutterEngine } from '@ohos/flutter_ohos'
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant'
import { DeepTestHost, DeepEngineConfigurer } from '../deep_test/DeepTestHost'
import { PackageProbe } from '../deep_test/PackageProbe'
import { SJImageLoader } from 'sijia_image/src/main/ets/components/plugin/loader/SJImageLoader'
import { SJLoadImage } from '../image_loader/SJLoadImage'
import { SJGetImageLocalPath } from '../image_loader/SJGetImageLocalPath'

/** 子引擎测试配置仅保存 ApplicationContext，不捕获 Ability 或引擎。 */
class ChildConfigurer implements DeepEngineConfigurer {
  private context: common.Context
  constructor(context: common.Context) { this.context = context }
  configure(engine: FlutterEngine): void {
    GeneratedPluginRegistrant.registerWith(engine)

  }
}

export default class EntryAbility extends FlutterAbility {
  private deepTestEnabled: boolean = false
  configureFlutterEngine(flutterEngine: FlutterEngine): void {
    super.configureFlutterEngine(flutterEngine)
    GeneratedPluginRegistrant.registerWith(flutterEngine)
    SJImageLoader.loadImageDelegate = new SJLoadImage(this.context.getApplicationContext(), this.context)
    SJImageLoader.getImageLocalPathDelegate = new SJGetImageLocalPath(this.context.getApplicationContext(), this.context)
    if (this.deepTestEnabled) DeepTestHost.shared(this.context).attachRoot(flutterEngine, this, new PackageProbe(), new ChildConfigurer(this.context.getApplicationContext()))
  }
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.deepTestEnabled = want.parameters?.['sjDeepTest'] === true || want.parameters?.['sjDeepTest'] === 'true'
    super.onCreate(want, launchParam)
  }
  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onNewWant(want, launchParam)
    if (this.deepTestEnabled && (want.parameters?.['sjDeepRunAgain'] === true || want.parameters?.['sjDeepRunAgain'] === 'true')) DeepTestHost.shared().runAgain()
  }
  onWindowStageCreate(stage: window.WindowStage): void {
    super.onWindowStageCreate(stage)
    if (this.deepTestEnabled) DeepTestHost.shared().trackView(this.getFlutterView())
  }
  onForeground(): void { super.onForeground(); if (this.deepTestEnabled) DeepTestHost.shared().lifecycle('foreground') }
  onBackground(): void { if (this.deepTestEnabled) DeepTestHost.shared().lifecycle('background'); super.onBackground() }
  onDestroy(): void {
    try { super.onDestroy() } finally { if (this.deepTestEnabled) DeepTestHost.shared().lifecycle('destroy') }
  }
}
