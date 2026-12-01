package ec.edu.ups.upsglam.web;

import ec.edu.ups.upsglam.dto.Dtos;
import ec.edu.ups.upsglam.service.ProcessingService;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;

@RestController
@RequestMapping("/api")
public class FiltersController {

    private final ProcessingService processing;

    public FiltersController(ProcessingService processing) {
        this.processing = processing;
    }

    @GetMapping("/filters")
    public Flux<Dtos.FilterDto> filters() {
        return processing.listFilters();
    }
}
