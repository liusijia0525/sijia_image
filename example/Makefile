FLUTTER_GIT_URL := git@gitee.com:harmonycommando_flutter/flutter.git
FLUTTER_HOME := /Users/sijia/flutter/sdk/hm_flutter_3.35.7
FLUTTER := $(FLUTTER_HOME)/bin/flutter

clean:
	flutter clean

get:
	flutter pub get

upgrade:
	flutter pub upgrade

doctor:
	flutter doctor --verbose

all:
	make clean && make get && make upgrade

pod:
	make all && cd ios && pod install && open Runner.xcworkspace

copy:
	# 删除 plugin 文件夹
	rm -rf ../ohos/src/main/ets/components/plugin
	# 删除 utils 文件夹
	rm -rf ../ohos/src/main/ets/components/utils
	# 删除 cpp 文件夹
	rm -rf ../ohos/src/main/cpp
	# 复制 plugin 文件夹
	@if [ -d ohos/flutter_plugin/src/main/ets/components/plugin ]; then cp -r ohos/flutter_plugin/src/main/ets/components/plugin ../ohos/src/main/ets/components/plugin; fi
	# 复制 utils 文件夹
	@if [ -d ohos/flutter_plugin/src/main/ets/components/utils ]; then cp -r ohos/flutter_plugin/src/main/ets/components/utils ../ohos/src/main/ets/components/utils; fi
	# 复制 cpp 文件夹
	@if [ -d ohos/flutter_plugin/src/main/cpp ]; then cp -r ohos/flutter_plugin/src/main/cpp ../ohos/src/main/cpp; fi

hap:
	$(MAKE) copy
	FLUTTER_GIT_URL="$(FLUTTER_GIT_URL)" FLUTTER_HOME="$(FLUTTER_HOME)" PATH="$(FLUTTER_HOME)/bin:$(PATH)" $(FLUTTER) build hap

run:
	$(MAKE) copy
	FLUTTER_GIT_URL="$(FLUTTER_GIT_URL)" FLUTTER_HOME="$(FLUTTER_HOME)" PATH="$(FLUTTER_HOME)/bin:$(PATH)" $(FLUTTER) run -d 127.0.0.1:5555 --debug

attach:
	FLUTTER_GIT_URL="$(FLUTTER_GIT_URL)" FLUTTER_HOME="$(FLUTTER_HOME)" PATH="$(FLUTTER_HOME)/bin:$(PATH)" $(FLUTTER) attach -d 127.0.0.1:5555
