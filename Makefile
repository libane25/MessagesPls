.PHONY: clean package
clean:
	rm -rf packages chatgpt-web-ios/Payload chatgpt-web-ios/ChatGPT-v101.ipa
package:
	bash chatgpt-web-ios/build.sh
	mkdir -p packages
	cp chatgpt-web-ios/ChatGPT-v101.ipa packages/ChatGPT-v101.ipa.deb
	ls -lh packages/

# ChatGPT v1.0.1 composer tab fix
