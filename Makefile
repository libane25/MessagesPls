.PHONY: clean package
clean:
	rm -rf packages muse-web-ios/Payload muse-web-ios/Muse-v132.ipa
package:
	bash muse-web-ios/build.sh
	mkdir -p packages
	cp muse-web-ios/Muse-v132.ipa packages/Muse-v132.ipa.deb
	ls -lh packages/

# Muse v1.3.2 smooth wrapper (solid fixed tab bar, lite CSS)
