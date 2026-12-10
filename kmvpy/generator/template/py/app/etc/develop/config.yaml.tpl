general:
  debug: false
  env: dev
  timezone: Asia/Shanghai
logging:
  level: INFO
  max_bytes: 1MB
  backup_count: 5
  path: ./logs
service:
  host: 127.0.0.1
  port: 15000
  workers: 1
  reload: false
i18n:
  path: locales
  locale: zh_CN
snowflake:
  worker_id: 1
  max_backwards_ms: 5
  epoch_year: 2020
  epoch_month: 1
  epoch_day: 1
auth_config:
  user:
    jwt:
      algorithm: RS256
      active_kid: k-47bb909603a45c3d8d22370d
      private_key_path: ./secrets/jwt-private-user-k-47bb909603a45c3d8d22370d.pem
      public_keys:
      - kid: k-47bb909603a45c3d8d22370d
        public_key_path: ./secrets/jwt-public-user-k-47bb909603a45c3d8d22370d.pem
      issuer: kmvpy
      audience: kmvpy-user-api
      access_token_lifetime_hours: 48.0
    session:
      idle_timeout_hours: 72.0
      absolute_timeout_hours: 720.0
      max_sessions_per_user: null
    redis:
      host: localhost
      port: 6379
      db: 1
      username: null
      password: password_by_kmvdata.com
      decode_responses: true
  admin:
    jwt:
      algorithm: RS256
      active_kid: k-0a5e6a765613ce2acd0af339
      private_key_path: ./secrets/jwt-private-admin-k-0a5e6a765613ce2acd0af339.pem
      public_keys:
      - kid: k-0a5e6a765613ce2acd0af339
        public_key_path: ./secrets/jwt-public-admin-k-0a5e6a765613ce2acd0af339.pem
      issuer: kmvpy
      audience: kmvpy-admin-api
      access_token_lifetime_hours: 48.0
    session:
      idle_timeout_hours: 72.0
      absolute_timeout_hours: 720.0
      max_sessions_per_user: 3
    redis:
      host: localhost
      port: 6379
      db: 10
      username: null
      password: password_by_kmvdata.com
      decode_responses: true
default_admin:
  username: admin
  password: password_by_kmvdata.com
default_storage:
  database:
    url: postgresql+asyncpg://kmvuser:password_by_kmvdata.com@localhost:5432/kmvdata
    pool_size: 10
    max_overflow: 5
    pool_recycle: 3600
    echo: false
    timeout: 60
    pool_pre_ping: true
    ssl: false
    options: -c timezone=Asia/Shanghai
  redis:
    host: localhost
    port: 6379
    db: 0
    username: null
    password: password_by_kmvdata.com
    decode_responses: true
