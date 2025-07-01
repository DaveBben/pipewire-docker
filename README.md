# PipeWire and ROC Docker Image

Minimal Debian-based Docker image that bundles **PipeWire**, **WirePlumber**, and **ROC toolkit**. Verified working for streaming and receiving audio over a network using UDP.

## Quick Start
One line copy paste. Make sure to **mount** a folder pointing to your local pipewire config files.

```bash
docker run --rm -it \
  --device /dev/snd \
  -v "$(pwd)/pipewire.d:/home/pipeuser/.config/pipewire/pipewire.conf.d" \
  -p 10001:10001/udp -p 10002:10002/udp -p 10003:10003/udp \
  -p 20001:20001/udp -p 20002:20002/udp -p 20003:20003/udp \
  --group-add "$(stat -c '%g' /dev/snd/controlC0)" \
  --user "$(id -u):$(id -g)" \
  -e AUTO_LINK_SOURCE=seed-microphone-mono \
  -e AUTO_LINK_TARGET=roc-sink \
  pipewire-docker
  ```

After ~20 seconds, you should see:

```
[entrypoint] PipeWire stack launched
[entrypoint] Linked seed-microphone-mono to ROC Sink
```


## Auto-linking Devices (Optional)
You can automatically link audio devices using the `AUTO_LINK_SOURCE` and `AUTO_LINK_TARGET` environment variables:

```bash
-e AUTO_LINK_SOURCE=seed-microphone-mono
-e AUTO_LINK_TARGET=roc-sink
```
This will wait for PipeWire to finish initializing, then it will run:

```bash
pw-link seed-microphone-mono roc-sink
```

![pw-top screenshot](/pw-top.png)

## Docker Compose
Here is an example docker-compose which will automatically link my microphone to my roc-sink

```yml
services:
  test:
    image: pipewire-docker
    container_name: test
    devices:
      - /dev/snd
    restart: unless-stopped
    volumes:
      - ./pipewire.conf.d:/home/pipeuser/.config/pipewire/pipewire.conf.d
    environment:
      - AUTO_LINK_SOURCE=seed-microphone-mono
      - AUTO_LINK_TARGET=roc-sink
    ports:
      - "10001:10001/udp"
      - "10002:10002/udp"
      - "10003:10003/udp"
      - "20001:20001/udp"
      - "20002:20002/udp"
      - "20003:20003/udp"
    user: "${UID}:${GID}"
    stdin_open: true
    tty: true
    group_add:
      - "${AUDIO_GID}"
```

## Customizing entrypoint.sh
All "the magic" happens in entrypoint.sh. It:

1. Sets up D-Bus
2. Launches PipeWire & WirePlumber
3. Optionally links devices if AUTO_LINK_* variables are set

You can override this by mounting your own script or extending the image.

## Building Locally

```bash
docker build -t pipewire-docker .
docker run --rm -it \
  --device /dev/snd \
  -v "$(pwd)/pipewire.conf.d:/home/pipeuser/.config/pipewire/pipewire.conf.d" \
  -p 10001:10001/udp \
  -p 10002:10002/udp \
  -p 10003:10003/udp \
  -p 20001:20001/udp \
  -p 20002:20002/udp \
  -p 20003:20003/udp \
  -e AUTO_LINK_SOURCE=seed-microphone-mono \
  -e AUTO_LINK_TARGET=roc-sink \ 
  --group-add "$(stat -c '%g' /dev/snd/controlC0)" \
  --user "$(id -u):$(id -g)" \
  pipewire-docker
```

## Commands Explained
```
docker run --rm -it \
  --device /dev/snd \  # Pass host ALSA sound devices through
  -v "$(pwd)/pipewire.d:/home/pipeuser/.config/pipewire/pipewire.conf.d" \  # Mount local pipewire config folder
  -p 10001:10001/udp \  # PipeWire ROC sender: source port
  -p 10002:10002/udp \  # PipeWire ROC sender: repair port
  -p 10003:10003/udp \  # PipeWire ROC sender: control port
  -p 20001:20001/udp \  # PipeWire ROC receiver: source port
  -p 20002:20002/udp \  # PipeWire ROC receiver: repair port
  -p 20003:20003/udp \  # PipeWire ROC receiver: control port
  --group-add "$(stat -c '%g' /dev/snd/controlC0)" \  # Add host audio GID to container for /dev/snd permissions
  --user "$(id -u):$(id -g)" \  # Run as current user to avoid permission issues
  -e AUTO_LINK_SOURCE=seed-microphone-mono \  # Automatically link this source node...
  -e AUTO_LINK_TARGET=roc-sink \              # ...to this target node (linked via pw-link if both exist)
  pipewire-docker  # The container image to run
  ```

## Extending
```dockerfile
FROM pipewire-docker:latest
CMD ["pw-play", "/samples/hello.wav", "--target", "roc-sink"]
```

## Credits:
* [Pipewire](https://pipewire.org)
* [ROC Toolkit](https://roc-streaming.org/toolkit/docs/)
* [Walker Griggs: PipeWire in Docker](https://walkergriggs.com/2022/12/03/pipewire_in_docker/)
