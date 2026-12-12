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
	# 复制 plugin 文件夹
	cp -r ../example/ohos/flutter_plugin/src/main/ets/components/plugin ../ohos/src/main/ets/components/plugin
	# 删除 cpp 文件夹
	rm -rf ../ohos/src/main/cpp
	# 复制 cpp 文件夹
	cp -r ../example/ohos/flutter_plugin/src/main/cpp ../ohos/src/main/cpp

run:
	make copy
	flutter run -d 127.0.0.1:5555 --debug

attach:
	flutter attach -d 127.0.0.1:5555
