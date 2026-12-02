FROM python:3.12-slim
# the test runner runs as a user of its own; /tests belongs to it, so pytest
# can write its cache
RUN useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin tester
WORKDIR /tests
RUN chown tester:tester /tests
COPY requirements.txt ./
RUN pip install --no-cache-dir --root-user-action=ignore -r requirements.txt
COPY --chown=tester:tester . .
USER tester
