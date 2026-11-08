import { Module } from '@nestjs/common';
import { AutomationEvaluatorService } from './automation-evaluator.service.js';

@Module({
  providers: [AutomationEvaluatorService],
  exports: [AutomationEvaluatorService],
})
export class AutomationModule {}
