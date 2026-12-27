# Supply a reviewed LiteLLM proxy base image pinned by digest.
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
COPY config.yaml /opt/gateway/config.yaml
ENTRYPOINT ["litellm"]
CMD ["--config", "/opt/gateway/config.yaml", "--host", "0.0.0.0", "--port", "4000"]
