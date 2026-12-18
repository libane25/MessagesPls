.PHONY: clean package
clean:
	rm -rf packages muse-web-ios/Payload muse-web-ios/Muse-v133.ipa
package:
	bash muse-web-ios/build.sh
	mkdir -p packages
	cp muse-web-ios/Muse-v133.ipa packages/Muse-v133.ipa.deb
	ls -lh packages/

# Muse v1.3.3 aggressive smooth wrapper (animations off, lite CSS v2)
