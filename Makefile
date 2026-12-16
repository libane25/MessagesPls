.PHONY: clean package
clean:
	rm -rf packages muse-web-ios/Payload muse-web-ios/Muse-v130.ipa
package:
	bash muse-web-ios/build.sh
	mkdir -p packages
	cp muse-web-ios/Muse-v130.ipa packages/Muse-v130.ipa.deb
	ls -lh packages/
