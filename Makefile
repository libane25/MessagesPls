.PHONY: clean package
clean:
	rm -rf packages chatgpt-web-ios/Payload chatgpt-web-ios/ChatGPT-v100.ipa
package:
	bash chatgpt-web-ios/build.sh
	mkdir -p packages
	cp chatgpt-web-ios/ChatGPT-v100.ipa packages/ChatGPT-v100.ipa.deb
	ls -lh packages/

# retry ChatGPT v1.0.0 build
