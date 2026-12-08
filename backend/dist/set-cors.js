"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const client_s3_1 = require("@aws-sdk/client-s3");
const env_1 = require("./config/env");
async function main() {
    console.log('Setting CORS policy for R2 bucket...');
    if (!env_1.config.R2_ACCESS_KEY_ID || !env_1.config.R2_SECRET_ACCESS_KEY || !env_1.config.R2_ENDPOINT || !env_1.config.R2_BUCKET_NAME) {
        console.error('Error: R2 credentials are not fully configured in your .env file.');
        return;
    }
    const s3Client = new client_s3_1.S3Client({
        region: 'auto',
        endpoint: env_1.config.R2_ENDPOINT,
        credentials: {
            accessKeyId: env_1.config.R2_ACCESS_KEY_ID,
            secretAccessKey: env_1.config.R2_SECRET_ACCESS_KEY,
        },
    });
    const command = new client_s3_1.PutBucketCorsCommand({
        Bucket: env_1.config.R2_BUCKET_NAME,
        CORSConfiguration: {
            CORSRules: [
                {
                    AllowedHeaders: ['Range', 'Content-Type', 'Accept', 'Origin'],
                    AllowedMethods: ['GET', 'HEAD', 'OPTIONS'],
                    AllowedOrigins: ['*'],
                    ExposeHeaders: ['Content-Range', 'Accept-Ranges', 'Content-Length', 'Content-Type'],
                    MaxAgeSeconds: 3000,
                },
            ],
        },
    });
    try {
        const response = await s3Client.send(command);
        console.log('Successfully set CORS policy on R2 bucket:', env_1.config.R2_BUCKET_NAME);
        console.log('Response:', response);
    }
    catch (error) {
        console.error('Failed to set CORS policy:', error);
    }
}
main();
