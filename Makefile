.PHONY: clean package
clean:
	rm -rf packages muse-web-ios/Payload muse-web-ios/Muse-v140.ipa
package:
	bash muse-web-ios/build.sh
	mkdir -p packages
	cp muse-web-ios/Muse-v140.ipa packages/Muse-v140.ipa.deb
	ls -lh packages/

# Muse v1.4.0 anti-hang smooth wrapper
