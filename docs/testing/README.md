# Testing

Môi trường test chạy hoàn toàn trên máy local, dùng database riêng `dacn_test`, không đụng tới `dacn_dev` hay server production.

## Dựng môi trường

```bash
# 1. Postgres (container trong compose.yaml; cổng lấy từ backend/.env)
docker compose --env-file backend/.env up -d

# 2. Database test sạch (chạy lại lúc nào cũng được)
docker compose exec -T postgres psql -U postgres -c 'DROP DATABASE IF EXISTS dacn_test' -c 'CREATE DATABASE dacn_test'

# 3. Backend :3000. Migration tự chạy khi khởi động (migrationsRun: true), admin được bootstrap từ backend/.env
cd backend && DB_NAME=dacn_test npm run start:dev

# 4. AI service :8000 (chạy từ gốc repo). Cần ai_service/skin_disease_swinv2_best.pth (đã gitignore) và GEMINI_API_KEY trong ai_service/.env
ai_service/.venv/bin/python -m pip install -r ai_service/requirements.txt pytest httpx
ai_service/.venv/bin/uvicorn ai_service.app:app --host 0.0.0.0 --port 8000
```

Kiểm tra: `curl localhost:3000/` trả `401`, `curl localhost:8000/health` trả `{"status":"ok",...}`.

## Chạy test

```bash
cd backend && npm run lint && npm test          # unit BE
ai_service/.venv/bin/python -m pytest ai_service/test_service.py
flutter analyze && flutter test                  # unit + widget FE
```
